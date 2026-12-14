import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/mobile_image_upload.dart';
import '../ui/network_photo.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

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
    MobileImageUpload? selectedImage;
    String? imageError;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create destination'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Destination name',
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: countryController,
                  decoration: const InputDecoration(
                    labelText: 'Country code',
                    hintText: 'e.g. GH',
                  ),
                ),
                const SizedBox(height: MobileSpacing.sm),
                if (selectedImage case final image?)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(MobileRadius.control),
                    child: Image.memory(
                      image.bytes,
                      width: MobileLayout.thumbnailWidth,
                      height: MobileLayout.thumbnailHeight,
                      fit: BoxFit.cover,
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      final image = await MobileImageUpload.pickFromGallery();
                      if (image != null && context.mounted) {
                        setDialogState(() {
                          selectedImage = image;
                          imageError = null;
                        });
                      }
                    } catch (error) {
                      if (context.mounted) {
                        setDialogState(() => imageError = error.toString());
                      }
                    }
                  },
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(
                    selectedImage == null
                        ? 'Add destination photo'
                        : 'Change photo',
                  ),
                ),
                if (imageError != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      imageError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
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
              onPressed: nameController.text.trim().isEmpty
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
      countryController.dispose();
      return;
    }
    final name = nameController.text.trim();
    final country = countryController.text.trim();
    final image = selectedImage;
    nameController.dispose();
    countryController.dispose();
    await _runAction(
      () async {
        String? imageFileId;
        if (image != null) {
          final uploadResponse = await image.upload(
            hospitalityApi,
            tenant: widget.session.tenant,
            path: 'files',
          );
          if (uploadResponse is! Map ||
              uploadResponse['fileId'] is! String ||
              (uploadResponse['fileId'] as String).trim().isEmpty) {
            throw const ApiFailure(
              'The destination photo upload response is invalid.',
            );
          }
          imageFileId = (uploadResponse['fileId'] as String).trim();
        }
        return hospitalityApi.postJson(
          'tourism/destinations',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {
            'name': name,
            'countryCode': country.isEmpty ? null : country.toUpperCase(),
            'description': null,
            'imageFileId': imageFileId,
          },
        );
      },
      image == null
          ? 'Destination created.'
          : 'Destination created with a photo.',
    );
  }

  Future<void> _createPackage() async {
    if (_destinations.isEmpty) {
      setState(
        () => _error = 'Create a destination before creating a package.',
      );
      return;
    }
    String? destinationId;
    final nameController = TextEditingController();
    final codeController = TextEditingController();
    final daysController = TextEditingController();
    final currencyController = TextEditingController();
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
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: codeController,
                  decoration: const InputDecoration(labelText: 'Package code'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Package name'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: daysController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Duration days'),
                ),
                const SizedBox(height: MobileSpacing.xs),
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
    if (destinationId == null) {
      nameController.dispose();
      codeController.dispose();
      daysController.dispose();
      currencyController.dispose();
      setState(() => _error = 'Choose a destination for this package.');
      return;
    }
    final code = codeController.text.trim();
    final name = nameController.text.trim();
    final durationDays = int.tryParse(daysController.text.trim());
    final currency = currencyController.text.trim().toUpperCase();
    nameController.dispose();
    codeController.dispose();
    daysController.dispose();
    currencyController.dispose();
    if (code.isEmpty ||
        name.isEmpty ||
        durationDays == null ||
        durationDays < 1 ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      setState(
        () => _error =
            'Enter a package code, name, positive duration, and three-letter currency code.',
      );
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'tourism/packages',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'id': null,
          'destinationId': destinationId,
          'code': code,
          'name': name,
          'description': null,
          'durationDays': durationDays,
          'currencyCode': currency,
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
    String? packageId;
    var startsOn = _today();
    var endsOn = _today();
    final minimumController = TextEditingController();
    final capacityController = TextEditingController();
    final priceController = TextEditingController();
    final costController = TextEditingController();
    final currencyController = TextEditingController(
      text: _packageCurrency(packageId),
    );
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
                  onChanged: (value) => setDialogState(() {
                    packageId = value;
                    currencyController.text = _packageCurrency(value);
                  }),
                ),
                const SizedBox(height: MobileSpacing.xs),
                OutlinedButton(
                  onPressed: () async {
                    final selected = await showDatePicker(
                      context: context,
                      initialDate:
                          DateTime.tryParse(startsOn) ?? DateTime.now(),
                      firstDate: MobileDateBounds.earliest(),
                      lastDate: MobileDateBounds.latest(),
                    );
                    if (selected != null) {
                      setDialogState(() => startsOn = _dateOnly(selected));
                    }
                  },
                  child: Text('Starts · $startsOn'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                OutlinedButton(
                  onPressed: () async {
                    final selected = await showDatePicker(
                      context: context,
                      initialDate: DateTime.tryParse(endsOn) ?? DateTime.now(),
                      firstDate: MobileDateBounds.earliest(),
                      lastDate: MobileDateBounds.latest(),
                    );
                    if (selected != null) {
                      setDialogState(() => endsOn = _dateOnly(selected));
                    }
                  },
                  child: Text('Ends · $endsOn'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: minimumController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Minimum travelers',
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: capacityController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Capacity'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: currencyController,
                  decoration: const InputDecoration(labelText: 'Currency'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: priceController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Price per traveler',
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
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
    if (packageId == null) {
      minimumController.dispose();
      capacityController.dispose();
      priceController.dispose();
      costController.dispose();
      currencyController.dispose();
      setState(() => _error = 'Choose a package for this departure.');
      return;
    }
    final minimum = int.tryParse(minimumController.text.trim());
    final capacity = int.tryParse(capacityController.text.trim());
    final price = double.tryParse(priceController.text.trim());
    final cost = double.tryParse(costController.text.trim());
    final currency = currencyController.text.trim().toUpperCase();
    minimumController.dispose();
    capacityController.dispose();
    priceController.dispose();
    costController.dispose();
    currencyController.dispose();
    if (minimum == null ||
        minimum < 1 ||
        capacity == null ||
        capacity < 1 ||
        price == null ||
        !price.isFinite ||
        price < 0 ||
        cost == null ||
        !cost.isFinite ||
        cost < 0 ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      setState(
        () => _error =
            'Enter positive traveler limits, nonnegative prices and costs, and a three-letter currency code.',
      );
      return;
    }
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

  String _packageCurrency(String? packageId) {
    for (final package in _packages) {
      if (_string(package, 'id') == packageId) {
        return _string(package, 'currencyCode') ?? '';
      }
    }
    return '';
  }

  String? _destinationImageForPackage(Map<String, dynamic> package) {
    final destinationId = _string(package, 'destinationId');
    if (destinationId == null) return null;
    for (final destination in _destinations) {
      if (_string(destination, 'id') == destinationId) {
        return _string(destination, 'imageUrl');
      }
    }
    return null;
  }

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
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_notice != null) _TourismBanner(message: _notice!, error: false),
      if (_dashboard == null)
        const _TourismEmpty(
          title: 'No tourism metrics',
          detail: 'Sales pipeline metrics are unavailable.',
        )
      else
        LayoutBuilder(
          builder: (context, constraints) {
            final columns =
                (constraints.maxWidth /
                        (MobileLayout.metricCardMinWidth +
                            MobileSpacing.buttonVertical))
                    .floor()
                    .clamp(1, 3)
                    .toInt();
            final width =
                (constraints.maxWidth -
                    MobileSpacing.buttonVertical * (columns - 1)) /
                columns;
            return Wrap(
              spacing: MobileSpacing.buttonVertical,
              runSpacing: MobileSpacing.buttonVertical,
              children: [
                _metricCard(
                  'Open leads',
                  _dashboard!['openLeads'],
                  width: width,
                ),
                _metricCard(
                  'Pending quotes',
                  _dashboard!['pendingQuotes'],
                  width: width,
                ),
                _metricCard(
                  'Expiring quotes',
                  _dashboard!['expiringQuotes'],
                  width: width,
                ),
                _metricCard(
                  'Upcoming departures',
                  _dashboard!['upcomingDepartures'],
                  width: width,
                ),
                _metricCard(
                  'Low-fill departures',
                  _dashboard!['lowFillDepartures'],
                  width: width,
                ),
              ],
            );
          },
        ),
      const SizedBox(height: MobileSpacing.fieldInset),
      FilledButton.icon(
        onPressed: _saving ? null : _createDestination,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: const Text('Create destination'),
      ),
      const SizedBox(height: MobileSpacing.buttonVertical),
      if (_destinations.isEmpty)
        const _TourismEmpty(
          title: 'No destinations',
          detail: 'Create a destination before packaging tours.',
        )
      else
        for (final destination in _destinations)
          Card(
            child: ListTile(
              leading: NetworkPhoto(
                url: _string(destination, 'imageUrl'),
                size: MobileLayout.compactThumbnailSize,
                placeholderIcon: Icons.place_outlined,
              ),
              title: Text(_string(destination, 'name') ?? 'Destination'),
              subtitle: Text(
                _string(destination, 'countryCode') ?? 'Country unavailable',
              ),
            ),
          ),
    ],
  );

  Widget _metricCard(String label, dynamic value, {required double width}) =>
      SizedBox(
        width: width,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(MobileSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: MobilePalette.mutedText),
                ),
                const SizedBox(height: MobileSpacing.xxs),
                Text(
                  '$value',
                  style: const TextStyle(
                    color: enamel,
                    fontSize: MobileTypography.headline,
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
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      FilledButton.icon(
        onPressed: _saving ? null : _createPackage,
        icon: const Icon(Icons.add),
        label: const Text('Create package'),
      ),
      const SizedBox(height: MobileSpacing.sm),
      if (_packages.isEmpty)
        const _TourismEmpty(
          title: 'No packages',
          detail: 'Create a package for an existing destination.',
        )
      else
        for (final package in _packages) ...[
          Card(
            child: ExpansionTile(
              leading: NetworkPhoto(
                url: _destinationImageForPackage(package),
                size: MobileLayout.compactThumbnailSize,
                placeholderIcon: Icons.route_outlined,
              ),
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
              childrenPadding: const EdgeInsets.fromLTRB(
                MobileSpacing.md,
                0,
                MobileSpacing.md,
                MobileSpacing.fieldInset,
              ),
              children: [
                _TourismSummary(
                  label: 'Duration',
                  value: '${package['durationDays'] ?? 0} days',
                ),
                _TourismSummary(
                  label: 'Currency',
                  value: _string(package, 'currencyCode') ?? 'Unavailable',
                ),
                const SizedBox(height: MobileSpacing.xs),
                Wrap(
                  spacing: MobileSpacing.xs,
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
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildDepartures() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      FilledButton.icon(
        onPressed: _saving ? null : _createDeparture,
        icon: const Icon(Icons.add),
        label: const Text('Create departure'),
      ),
      const SizedBox(height: MobileSpacing.sm),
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
              childrenPadding: const EdgeInsets.fromLTRB(
                MobileSpacing.md,
                0,
                MobileSpacing.md,
                MobileSpacing.fieldInset,
              ),
              children: [
                _TourismSummary(
                  label: 'Capacity',
                  value: '${departure['capacity'] ?? 0}',
                ),
                _TourismSummary(
                  label: 'Travelers',
                  value: '${departure['confirmedTravelers'] ?? 0}',
                ),
                const SizedBox(height: MobileSpacing.xs),
                Wrap(
                  spacing: MobileSpacing.xs,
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
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );
}

class _TourismSummary extends StatelessWidget {
  const _TourismSummary({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MobileSummaryRow(
    label: label,
    value: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
  );
}

class _TourismBanner extends StatelessWidget {
  const _TourismBanner({required this.message, required this.error});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(MobileSpacing.sm),
    margin: const EdgeInsets.only(bottom: MobileSpacing.buttonVertical),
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

class _TourismEmpty extends StatelessWidget {
  const _TourismEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.travel_explore,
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

class _TourismError extends StatelessWidget {
  const _TourismError({required this.message, required this.onRetry});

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

String _today() => _dateOnly(DateTime.now());

String _dateOnly(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';
