import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/mobile_image_upload.dart';
import '../ui/network_photo.dart';
import '../ui/mobile_theme.dart';

class DiningReservationsScreen extends StatefulWidget {
  const DiningReservationsScreen({
    super.key,
    required this.session,
    this.initialVenueId,
  });

  final MobileSession session;
  final String? initialVenueId;

  @override
  State<DiningReservationsScreen> createState() =>
      _DiningReservationsScreenState();
}

class _DiningReservationsScreenState extends State<DiningReservationsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _tables = [];
  List<Map<String, dynamic>> _sections = [];
  List<Map<String, dynamic>> _reservations = [];
  String? _venueId;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _venueId = widget.initialVenueId;
    _tabs = TabController(length: 2, vsync: this);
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
          _tables = [];
          _sections = [];
          _reservations = [];
          _loading = false;
        });
        return;
      }
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'dining-tables',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId, 'page': '1', 'pageSize': '100'},
        ),
        hospitalityApi.getRows(
          'dining-tables/sections',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId},
        ),
        hospitalityApi.getJson(
          'reservations',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId, 'page': '1', 'pageSize': '100'},
        ),
      ]);
      final tablePage = responses[0];
      final reservationPage = responses[2];
      if (tablePage is! Map ||
          tablePage['items'] is! List ||
          reservationPage is! Map ||
          reservationPage['items'] is! List) {
        throw const FormatException(
          'Dining table or reservation data is invalid.',
        );
      }
      if (!mounted) return;
      setState(() {
        _venueId = venueId;
        _venues = venues;
        _tables = (tablePage['items'] as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _sections = responses[1] as List<Map<String, dynamic>>;
        _reservations = (reservationPage['items'] as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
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

  Future<void> _createTable() async {
    if (_venueId == null) return;
    final labelController = TextEditingController();
    final capacityController = TextEditingController();
    String? sectionId;
    MobileImageUpload? selectedImage;
    String? imageError;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create table'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: labelController,
                decoration: const InputDecoration(labelText: 'Table label'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextField(
                controller: capacityController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Seat capacity'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              DropdownButtonFormField<String>(
                initialValue: sectionId,
                decoration: const InputDecoration(labelText: 'Section'),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Unassigned'),
                  ),
                  for (final section in _sections)
                    if (_string(section, 'id') case final String id)
                      DropdownMenuItem(
                        value: id,
                        child: Text(_string(section, 'name') ?? 'Section'),
                      ),
                ],
                onChanged: (value) => setDialogState(() => sectionId = value),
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
                  selectedImage == null ? 'Add table photo' : 'Change photo',
                ),
              ),
              if (imageError != null)
                Text(
                  imageError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: labelController.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) {
      labelController.dispose();
      capacityController.dispose();
      return;
    }
    final label = labelController.text.trim();
    final capacity = int.tryParse(capacityController.text.trim());
    labelController.dispose();
    capacityController.dispose();
    if (capacity == null || capacity < 1) {
      setState(() => _error = 'Enter a positive whole-number seat capacity.');
      return;
    }
    await _runAction(
      () async {
        final response = await hospitalityApi.postJson(
          'dining-tables',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {
            'venueId': _venueId,
            'label': label,
            'seatCapacity': capacity,
            'sectionId': sectionId,
          },
        );
        if (selectedImage != null) {
          final id = response is Map
              ? _string(Map<String, dynamic>.from(response), 'id')
              : null;
          if (id == null) {
            throw const ApiFailure(
              'The table was created, but its ID was not returned for the photo.',
            );
          }
          await selectedImage!.upload(
            hospitalityApi,
            tenant: widget.session.tenant,
            path: 'dining-tables/$id/photos',
          );
        }
      },
      selectedImage == null
          ? 'Dining table created.'
          : 'Dining table created with photo.',
    );
  }

  Future<void> _changeTableStatus(
    Map<String, dynamic> table,
    String status,
  ) async {
    final id = _string(table, 'id');
    if (id == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'dining-tables/$id/status',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'status': status},
      ),
      'Table marked $status.',
    );
  }

  Future<void> _uploadTablePhoto(Map<String, dynamic> table) async {
    final id = _string(table, 'id');
    if (id == null || _saving) return;
    try {
      final image = await MobileImageUpload.pickFromGallery();
      if (image == null || !mounted) return;
      await _runAction(() async {
        final response = await image.upload(
          hospitalityApi,
          tenant: widget.session.tenant,
          path: 'dining-tables/$id/photos',
        );
        if (response is! Map ||
            response['photoUrl'] is! String ||
            (response['photoUrl'] as String).trim().isEmpty) {
          throw const ApiFailure('The table photo upload response is invalid.');
        }
      }, 'Table photo uploaded.');
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not upload table photo: $error');
      }
    }
  }

  Future<void> _createReservation() async {
    if (_venueId == null) return;
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final partyController = TextEditingController();
    var reservationTime = DateTime.now()
        .add(const Duration(hours: 1))
        .toIso8601String();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create reservation'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Customer name'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Customer phone',
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: partyController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Party size'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                OutlinedButton.icon(
                  onPressed: () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate:
                          DateTime.tryParse(reservationTime) ?? DateTime.now(),
                      firstDate: MobileDateBounds.earliest(),
                      lastDate: MobileDateBounds.latest(),
                    );
                    if (date == null) return;
                    setDialogState(() {
                      final existing =
                          DateTime.tryParse(reservationTime) ?? DateTime.now();
                      reservationTime = DateTime(
                        date.year,
                        date.month,
                        date.day,
                        existing.hour,
                        existing.minute,
                      ).toIso8601String();
                    });
                  },
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text('Date · ${reservationTime.substring(0, 10)}'),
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
      phoneController.dispose();
      partyController.dispose();
      return;
    }
    final name = nameController.text.trim();
    final phone = phoneController.text.trim();
    final partySize = int.tryParse(partyController.text.trim());
    nameController.dispose();
    phoneController.dispose();
    partyController.dispose();
    if (name.isEmpty || partySize == null || partySize < 1) {
      setState(() => _error = 'Enter a customer name and positive party size.');
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'reservations',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': _venueId,
          'customerName': name,
          'customerPhone': phone.isEmpty ? null : phone,
          'partySize': partySize,
          'reservationTime': reservationTime,
          'notes': null,
        },
      ),
      'Reservation created.',
    );
  }

  Future<void> _reservationAction(
    Map<String, dynamic> reservation,
    String action,
  ) async {
    final id = _string(reservation, 'id');
    if (id == null) return;
    String? tableId;
    if (action == 'seat') {
      String? selectedTableId;
      tableId = await showDialog<String>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Seat reservation'),
            content: DropdownButtonFormField<String>(
              initialValue: selectedTableId,
              decoration: const InputDecoration(labelText: 'Dining table'),
              items: [
                for (final table in _tables)
                  if (_string(table, 'id') case final String id)
                    DropdownMenuItem(
                      value: id,
                      child: Text(_string(table, 'label') ?? 'Table'),
                    ),
              ],
              onChanged: (value) =>
                  setDialogState(() => selectedTableId = value),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: selectedTableId == null
                    ? null
                    : () => Navigator.pop(context, selectedTableId),
                child: const Text('Seat'),
              ),
            ],
          ),
        ),
      );
    }
    if (action == 'seat' && tableId == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        action == 'seat' ? 'reservations/$id/seat' : 'reservations/$id/$action',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: action == 'seat' ? {'diningTableId': tableId} : const {},
      ),
      switch (action) {
        'confirm' => 'Reservation confirmed.',
        'seat' => 'Reservation seated.',
        'complete' => 'Reservation completed.',
        'no-show' => 'Reservation marked no-show.',
        'cancel' => 'Reservation cancelled.',
        _ => 'Reservation updated.',
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Tables & reservations'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
      bottom: TabBar(
        controller: _tabs,
        tabs: const [
          Tab(text: 'Tables'),
          Tab(text: 'Reservations'),
        ],
      ),
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _saving
          ? null
          : () => _tabs.index == 0 ? _createTable() : _createReservation(),
      icon: const Icon(Icons.add),
      label: Text(_tabs.index == 0 ? 'Create table' : 'Create reservation'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _DiningError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MobileSpacing.fieldInset,
                    MobileSpacing.sm,
                    MobileSpacing.fieldInset,
                    0,
                  ),
                  child: DropdownButtonFormField<String>(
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
                ),
                if (_notice != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      MobileSpacing.fieldInset,
                      MobileSpacing.xs,
                      MobileSpacing.fieldInset,
                      0,
                    ),
                    child: _DiningBanner(message: _notice!, error: false),
                  ),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [_buildTables(), _buildReservations()],
                  ),
                ),
              ],
            ),
          ),
  );

  Widget _buildTables() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_tables.isEmpty)
        const _DiningEmpty(
          title: 'No tables',
          detail: 'Create a dining table for this property.',
        )
      else
        for (final table in _tables) ...[
          Card(
            child: ListTile(
              leading: NetworkPhoto(
                url: _string(table, 'photoUrl'),
                size: MobileLayout.compactThumbnailSize,
                placeholderIcon: Icons.table_restaurant_outlined,
              ),
              title: Text(
                _string(table, 'label') ?? 'Table',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${table['seatCapacity'] ?? 0} seats · '
                '${_string(table, 'status') ?? 'Unknown'}',
              ),
              trailing: PopupMenuButton<String>(
                tooltip: 'Table actions',
                onSelected: (action) {
                  if (action == 'photo') _uploadTablePhoto(table);
                  if (action != 'photo') _changeTableStatus(table, action);
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'photo',
                    child: Text('Upload or change photo'),
                  ),
                  const PopupMenuItem(value: 'Available', child: Text('Clear')),
                  const PopupMenuItem(value: 'Occupied', child: Text('Seat')),
                  const PopupMenuItem(
                    value: 'Reserved',
                    child: Text('Reserve'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildReservations() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_reservations.isEmpty)
        const _DiningEmpty(
          title: 'No reservations',
          detail: 'Create a reservation for this property.',
        )
      else
        for (final reservation in _reservations) ...[
          Card(
            child: ExpansionTile(
              title: Text(
                _string(reservation, 'customerName') ?? 'Guest',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${reservation['partySize'] ?? 0} guests · '
                '${_string(reservation, 'status') ?? 'Unknown'}',
              ),
              childrenPadding: const EdgeInsets.fromLTRB(
                MobileSpacing.md,
                0,
                MobileSpacing.md,
                MobileSpacing.fieldInset,
              ),
              children: [
                Text(
                  'Time: ${_string(reservation, 'reservationTime') ?? 'Unavailable'}',
                ),
                const SizedBox(height: MobileSpacing.xs),
                Wrap(
                  spacing: MobileSpacing.xs,
                  children: [
                    if (_string(reservation, 'status') == 'Requested')
                      OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => _reservationAction(reservation, 'confirm'),
                        child: const Text('Confirm'),
                      ),
                    if (_string(reservation, 'status') == 'Confirmed')
                      OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => _reservationAction(reservation, 'seat'),
                        child: const Text('Seat'),
                      ),
                    if (_string(reservation, 'status') == 'Seated')
                      OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => _reservationAction(reservation, 'complete'),
                        child: const Text('Complete'),
                      ),
                    if (_string(reservation, 'status') == 'Requested' ||
                        _string(reservation, 'status') == 'Confirmed')
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => _reservationAction(reservation, 'cancel'),
                        child: const Text('Cancel'),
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

class _DiningBanner extends StatelessWidget {
  const _DiningBanner({required this.message, required this.error});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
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

class _DiningEmpty extends StatelessWidget {
  const _DiningEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.table_restaurant_outlined,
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

class _DiningError extends StatelessWidget {
  const _DiningError({required this.message, required this.onRetry});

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
