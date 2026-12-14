import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/idempotency_key.dart';
import '../data/mobile_image_upload.dart';
import '../ui/network_photo.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

class HotelPmsScreen extends StatefulWidget {
  const HotelPmsScreen({super.key, required this.session, this.initialVenueId});

  final MobileSession session;
  final String? initialVenueId;

  @override
  State<HotelPmsScreen> createState() => _HotelPmsScreenState();
}

class _HotelPmsScreenState extends State<HotelPmsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _roomTypes = [];
  List<Map<String, dynamic>> _rooms = [];
  List<Map<String, dynamic>> _guests = [];
  List<Map<String, dynamic>> _reservations = [];
  List<Map<String, dynamic>> _housekeeping = [];
  String? _venueId;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _venueId = widget.initialVenueId;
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
          _roomTypes = [];
          _rooms = [];
          _guests = [];
          _reservations = [];
          _housekeeping = [];
          _loading = false;
        });
        return;
      }
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getRows(
          'hotel/room-types',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId},
        ),
        hospitalityApi.getRows(
          'hotel/rooms',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId},
        ),
        hospitalityApi.getJson(
          'hotel/guests',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'page': '1', 'pageSize': '100'},
        ),
        hospitalityApi.getJson(
          'hotel/reservations',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId, 'page': '1', 'pageSize': '100'},
        ),
        hospitalityApi.getJson(
          'hotel/housekeeping',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId, 'page': '1', 'pageSize': '100'},
        ),
      ]);
      final guestsPage = responses[2];
      final reservationsPage = responses[3];
      final housekeepingPage = responses[4];
      if (guestsPage is! Map ||
          reservationsPage is! Map ||
          housekeepingPage is! Map) {
        throw const FormatException('Hotel PMS returned invalid data.');
      }
      final guests = _pageItems(guestsPage);
      final reservations = _pageItems(reservationsPage);
      final housekeeping = _pageItems(housekeepingPage);
      if (!mounted) return;
      setState(() {
        _venueId = venueId;
        _venues = venues;
        _roomTypes = responses[0] as List<Map<String, dynamic>>;
        _rooms = responses[1] as List<Map<String, dynamic>>;
        _guests = guests;
        _reservations = reservations;
        _housekeeping = housekeeping;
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

  List<Map<String, dynamic>> _pageItems(dynamic page) {
    if (page is! Map || page['items'] is! List) {
      throw const FormatException('A Hotel PMS list response is invalid.');
    }
    return (page['items'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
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

  Future<void> _createGuest() async {
    final firstName = TextEditingController();
    final lastName = TextEditingController();
    final email = TextEditingController();
    final phone = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create hotel guest'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: firstName,
                decoration: const InputDecoration(labelText: 'First name'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextField(
                controller: lastName,
                decoration: const InputDecoration(labelText: 'Last name'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone'),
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
                firstName.text.trim().isEmpty || lastName.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, true),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (result != true || !mounted) {
      firstName.dispose();
      lastName.dispose();
      email.dispose();
      phone.dispose();
      return;
    }
    final values = (
      firstName.text.trim(),
      lastName.text.trim(),
      email.text.trim(),
      phone.text.trim(),
    );
    firstName.dispose();
    lastName.dispose();
    email.dispose();
    phone.dispose();
    await _runAction(
      () => hospitalityApi.postJson(
        'hotel/guests',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'idempotencyKey': newIdempotencyKey(),
          'firstName': values.$1,
          'lastName': values.$2,
          'email': values.$3.isEmpty ? null : values.$3,
          'phone': values.$4.isEmpty ? null : values.$4,
        },
      ),
      'Guest created.',
    );
  }

  Future<void> _createRoom() async {
    if (_venueId == null) return;
    if (_roomTypes.isEmpty) {
      setState(() => _error = 'Create a room type before creating a room.');
      return;
    }
    final roomNumberController = TextEditingController();
    final floorController = TextEditingController();
    String? roomTypeId;
    String? status;
    MobileImageUpload? selectedImage;
    String? imageError;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create room'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: roomNumberController,
                  decoration: const InputDecoration(labelText: 'Room number'),
                  onChanged: (_) => setDialogState(() {}),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: floorController,
                  decoration: const InputDecoration(
                    labelText: 'Floor (optional)',
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: roomTypeId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Room type'),
                  items: [
                    for (final roomType in _roomTypes)
                      if (_string(roomType, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(_string(roomType, 'name') ?? 'Room type'),
                        ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => roomTypeId = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: status,
                  decoration: const InputDecoration(
                    labelText: 'Initial status',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'VacantClean',
                      child: Text('Vacant clean'),
                    ),
                    DropdownMenuItem(
                      value: 'VacantDirty',
                      child: Text('Vacant dirty'),
                    ),
                    DropdownMenuItem(
                      value: 'OutOfService',
                      child: Text('Out of service'),
                    ),
                  ],
                  onChanged: (value) => setDialogState(() => status = value),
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
                    selectedImage == null ? 'Add room photo' : 'Change photo',
                  ),
                ),
                if (imageError != null)
                  Text(
                    imageError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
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
              onPressed:
                  roomNumberController.text.trim().isEmpty ||
                      roomTypeId == null ||
                      status == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) {
      roomNumberController.dispose();
      floorController.dispose();
      return;
    }
    if (roomTypeId == null || status == null) {
      roomNumberController.dispose();
      floorController.dispose();
      setState(() => _error = 'Choose a room type and initial status.');
      return;
    }
    final roomNumber = roomNumberController.text.trim();
    final floor = floorController.text.trim();
    roomNumberController.dispose();
    floorController.dispose();
    await _runAction(() async {
      final response = await hospitalityApi.postJson(
        'hotel/rooms',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'idempotencyKey': newIdempotencyKey(),
          'venueId': _venueId,
          'roomTypeId': roomTypeId,
          'roomNumber': roomNumber,
          'floor': floor.isEmpty ? null : floor,
          'initialStatus': status,
          'features': null,
        },
      );
      if (selectedImage != null) {
        final id = response is Map
            ? _string(Map<String, dynamic>.from(response), 'id')
            : null;
        if (id == null) {
          throw const ApiFailure(
            'The room was created, but its ID was not returned for the photo.',
          );
        }
        await selectedImage!.upload(
          hospitalityApi,
          tenant: widget.session.tenant,
          path: 'hotel/rooms/$id/photos',
        );
      }
    }, selectedImage == null ? 'Room created.' : 'Room created with photo.');
  }

  Future<void> _createReservation() async {
    if (_venueId == null) return;
    if (_guests.isEmpty) {
      setState(() => _error = 'Create a guest before booking a reservation.');
      return;
    }
    if (_roomTypes.isEmpty) {
      setState(
        () => _error = 'Create a room type before booking a reservation.',
      );
      return;
    }
    String? guestId;
    String? roomTypeId;
    var checkIn = _today();
    var checkOut = _dateOnly(DateTime.now().add(const Duration(days: 1)));
    int? adults;
    int? children;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create reservation'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: guestId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Guest'),
                  items: [
                    for (final guest in _guests)
                      if (_string(guest, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            '${_string(guest, 'firstName') ?? ''} ${_string(guest, 'lastName') ?? ''}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  ],
                  onChanged: (value) => setDialogState(() => guestId = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: roomTypeId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Room type'),
                  items: [
                    for (final roomType in _roomTypes)
                      if (_string(roomType, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(_string(roomType, 'name') ?? 'Room type'),
                        ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => roomTypeId = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<int>(
                  initialValue: adults,
                  decoration: const InputDecoration(labelText: 'Adults'),
                  items: [
                    for (var value = 1; value <= 12; value++)
                      DropdownMenuItem(value: value, child: Text('$value')),
                  ],
                  onChanged: (value) => setDialogState(() => adults = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<int>(
                  initialValue: children,
                  decoration: const InputDecoration(labelText: 'Children'),
                  items: [
                    for (var value = 0; value <= 12; value++)
                      DropdownMenuItem(value: value, child: Text('$value')),
                  ],
                  onChanged: (value) => setDialogState(() => children = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                OutlinedButton.icon(
                  onPressed: () async {
                    final selected = await showDatePicker(
                      context: context,
                      initialDate: DateTime.tryParse(checkIn) ?? DateTime.now(),
                      firstDate: MobileDateBounds.earliest(),
                      lastDate: MobileDateBounds.latest(),
                    );
                    if (selected != null) {
                      setDialogState(() => checkIn = _dateOnly(selected));
                    }
                  },
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text('Check-in · $checkIn'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                OutlinedButton.icon(
                  onPressed: () async {
                    final selected = await showDatePicker(
                      context: context,
                      initialDate:
                          DateTime.tryParse(checkOut) ??
                          DateTime.now().add(const Duration(days: 1)),
                      firstDate: MobileDateBounds.earliest(),
                      lastDate: MobileDateBounds.latest(),
                    );
                    if (selected != null) {
                      setDialogState(() => checkOut = _dateOnly(selected));
                    }
                  },
                  icon: const Icon(Icons.event_outlined),
                  label: Text('Check-out · $checkOut'),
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
                  guestId == null ||
                      roomTypeId == null ||
                      adults == null ||
                      children == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) return;
    if (guestId == null ||
        roomTypeId == null ||
        adults == null ||
        children == null) {
      setState(
        () =>
            _error = 'Choose a guest, room type, adult count, and child count.',
      );
      return;
    }
    if (DateTime.parse(checkOut).isBefore(DateTime.parse(checkIn))) {
      setState(() => _error = 'Check-out must be on or after check-in.');
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'hotel/reservations',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'idempotencyKey': newIdempotencyKey(),
          'venueId': _venueId,
          'guestId': guestId,
          'roomTypeId': roomTypeId,
          'roomId': null,
          'checkIn': checkIn,
          'checkOut': checkOut,
          'adults': adults,
          'children': children,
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
    if (id == null || _saving) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'hotel/reservations/$id/$action',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      switch (action) {
        'check-in' => 'Guest checked in.',
        'check-out' => 'Guest checked out.',
        'cancel' => 'Reservation cancelled.',
        'no-show' => 'Reservation marked as no-show.',
        _ => 'Reservation updated.',
      },
    );
  }

  Future<void> _changeRoomStatus(Map<String, dynamic> room) async {
    final id = _string(room, 'id');
    if (id == null || _saving) return;
    var status = _string(room, 'status') ?? 'VacantDirty';
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Change room status'),
          content: DropdownButtonFormField<String>(
            initialValue: status,
            decoration: const InputDecoration(labelText: 'Status'),
            items: const [
              DropdownMenuItem(
                value: 'VacantClean',
                child: Text('Vacant clean'),
              ),
              DropdownMenuItem(
                value: 'VacantDirty',
                child: Text('Vacant dirty'),
              ),
              DropdownMenuItem(value: 'Occupied', child: Text('Occupied')),
              DropdownMenuItem(
                value: 'OutOfService',
                child: Text('Out of service'),
              ),
            ],
            onChanged: (value) =>
                setDialogState(() => status = value ?? status),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, status),
              child: const Text('Update'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    await _runAction(
      () => hospitalityApi.putJson(
        'hotel/rooms/$id/status',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'status': result},
      ),
      'Room status updated.',
    );
  }

  Future<void> _uploadRoomPhoto(Map<String, dynamic> room) async {
    final id = _string(room, 'id');
    if (id == null || _saving) return;
    try {
      final image = await MobileImageUpload.pickFromGallery();
      if (image == null || !mounted) return;
      await _runAction(() async {
        final response = await image.upload(
          hospitalityApi,
          tenant: widget.session.tenant,
          path: 'hotel/rooms/$id/photos',
        );
        if (response is! Map ||
            response['photoUrl'] is! String ||
            (response['photoUrl'] as String).trim().isEmpty) {
          throw const ApiFailure('The room photo upload response is invalid.');
        }
      }, 'Room photo uploaded.');
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not upload room photo: $error');
      }
    }
  }

  Future<void> _createHousekeepingTask() async {
    if (_venueId == null || _rooms.isEmpty) {
      setState(
        () => _error = 'Add a room before creating a housekeeping task.',
      );
      return;
    }
    String? roomId;
    String? priority;
    String? dueAt;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create housekeeping task'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: roomId,
                decoration: const InputDecoration(labelText: 'Room'),
                items: [
                  for (final room in _rooms)
                    if (_string(room, 'id') case final String id)
                      DropdownMenuItem(
                        value: id,
                        child: Text(_string(room, 'roomNumber') ?? 'Room'),
                      ),
                ],
                onChanged: (value) => setDialogState(() => roomId = value),
              ),
              const SizedBox(height: MobileSpacing.xs),
              DropdownButtonFormField<String>(
                initialValue: priority,
                decoration: const InputDecoration(labelText: 'Priority'),
                items: const [
                  DropdownMenuItem(value: 'Low', child: Text('Low')),
                  DropdownMenuItem(value: 'Normal', child: Text('Normal')),
                  DropdownMenuItem(value: 'High', child: Text('High')),
                  DropdownMenuItem(value: 'Urgent', child: Text('Urgent')),
                ],
                onChanged: (value) => setDialogState(() => priority = value),
              ),
              const SizedBox(height: MobileSpacing.xs),
              OutlinedButton.icon(
                onPressed: () async {
                  final selected = await showDatePicker(
                    context: context,
                    initialDate:
                        DateTime.tryParse(dueAt ?? '') ?? DateTime.now(),
                    firstDate: MobileDateBounds.earliest(),
                    lastDate: MobileDateBounds.latest(),
                  );
                  if (selected != null) {
                    setDialogState(() => dueAt = _dateOnly(selected));
                  }
                },
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(dueAt == null ? 'Choose due date' : 'Due · $dueAt'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: roomId == null || priority == null || dueAt == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) return;
    final selectedRoomId = roomId;
    final selectedPriority = priority;
    final selectedDueAt = dueAt;
    if (selectedRoomId == null ||
        selectedPriority == null ||
        selectedDueAt == null) {
      setState(() => _error = 'Choose a room, priority, and due date.');
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'hotel/housekeeping',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'idempotencyKey': newIdempotencyKey(),
          'roomId': selectedRoomId,
          'priority': selectedPriority,
          'dueAt': '${selectedDueAt}T00:00:00Z',
        },
      ),
      'Housekeeping task created.',
    );
  }

  Future<void> _changeHousekeepingStatus(Map<String, dynamic> task) async {
    final id = _string(task, 'id');
    if (id == null || _saving) return;
    var status = _string(task, 'status') ?? 'Pending';
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Change task status'),
          content: DropdownButtonFormField<String>(
            initialValue: status,
            decoration: const InputDecoration(labelText: 'Status'),
            items: const [
              DropdownMenuItem(value: 'Pending', child: Text('Pending')),
              DropdownMenuItem(value: 'Assigned', child: Text('Assigned')),
              DropdownMenuItem(value: 'InProgress', child: Text('In progress')),
              DropdownMenuItem(value: 'Inspected', child: Text('Inspected')),
              DropdownMenuItem(value: 'Completed', child: Text('Completed')),
              DropdownMenuItem(value: 'Cancelled', child: Text('Cancelled')),
            ],
            onChanged: (value) =>
                setDialogState(() => status = value ?? status),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, status),
              child: const Text('Update'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'hotel/housekeeping/$id/status',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'status': result},
      ),
      'Housekeeping status updated.',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Hotel PMS'),
      actions: [
        IconButton(
          tooltip: 'Refresh hotel',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
      bottom: TabBar(
        controller: _tabs,
        tabs: const [
          Tab(text: 'Reservations'),
          Tab(text: 'Rooms'),
          Tab(text: 'Housekeeping'),
        ],
      ),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _HotelError(message: _error!, onRetry: _load)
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
                    onChanged: _saving
                        ? null
                        : (value) {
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
                    child: _HotelBanner(message: _notice!, error: false),
                  ),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [
                      _buildReservations(),
                      _buildRooms(),
                      _buildHousekeeping(),
                    ],
                  ),
                ),
              ],
            ),
          ),
  );

  Widget _buildReservations() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    physics: const AlwaysScrollableScrollPhysics(),
    children: [
      Wrap(
        spacing: MobileSpacing.xs,
        children: [
          OutlinedButton.icon(
            onPressed: _saving ? null : _createGuest,
            icon: const Icon(Icons.person_add_outlined),
            label: const Text('Create guest'),
          ),
          FilledButton.icon(
            onPressed: _saving ? null : _createReservation,
            icon: const Icon(Icons.add),
            label: const Text('Create reservation'),
          ),
        ],
      ),
      const SizedBox(height: MobileSpacing.sm),
      if (_reservations.isEmpty)
        const _HotelEmpty(
          title: 'No reservations',
          detail: 'Create a guest and reservation for this property.',
        )
      else
        for (final reservation in _reservations) ...[
          _reservationCard(reservation),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _reservationCard(Map<String, dynamic> reservation) {
    final status = _string(reservation, 'status') ?? 'Unknown';
    final guestName = [
      _string(reservation, 'guestFirstName'),
      _string(reservation, 'guestLastName'),
    ].whereType<String>().join(' ').trim();
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.event_available_outlined, color: indigo),
        title: Text(
          guestName.isEmpty
              ? _string(reservation, 'confirmationCode') ?? 'Reservation'
              : guestName,
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${_string(reservation, 'checkIn') ?? ''} – '
          '${_string(reservation, 'checkOut') ?? ''} · $status',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          _HotelSummary(
            label: 'Room',
            value: _string(reservation, 'roomNumber') ?? 'Not assigned',
          ),
          _HotelSummary(
            label: 'Guests',
            value:
                '${reservation['adults'] ?? 0} adults · ${reservation['children'] ?? 0} children',
          ),
          const SizedBox(height: MobileSpacing.xs),
          Wrap(
            spacing: MobileSpacing.xs,
            children: [
              if (status == 'Confirmed' || status == 'Pending')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _reservationAction(reservation, 'check-in'),
                  child: const Text('Check in'),
                ),
              if (status == 'CheckedIn')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _reservationAction(reservation, 'check-out'),
                  child: const Text('Check out'),
                ),
              if (status == 'Confirmed' || status == 'Pending')
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => _reservationAction(reservation, 'cancel'),
                  child: const Text('Cancel'),
                ),
              if (status == 'Confirmed')
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => _reservationAction(reservation, 'no-show'),
                  child: const Text('No-show'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRooms() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    physics: const AlwaysScrollableScrollPhysics(),
    children: [
      FilledButton.icon(
        onPressed: _saving ? null : _createRoom,
        icon: const Icon(Icons.add),
        label: const Text('Create room'),
      ),
      const SizedBox(height: MobileSpacing.buttonVertical),
      if (_rooms.isEmpty)
        const _HotelEmpty(
          title: 'No rooms',
          detail: 'Create rooms in property setup.',
        )
      else
        for (final room in _rooms) ...[
          Card(
            child: ListTile(
              leading: NetworkPhoto(
                url: _string(room, 'photoUrl'),
                size: MobileLayout.compactThumbnailSize,
                placeholderIcon: Icons.bed_outlined,
              ),
              title: Text(
                _string(room, 'roomNumber') ?? 'Room',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_string(room, 'roomTypeName') ?? 'Room type'} · '
                '${_string(room, 'status') ?? 'Unknown'}',
              ),
              trailing: PopupMenuButton<String>(
                tooltip: 'Room actions',
                onSelected: (action) {
                  if (action == 'photo') _uploadRoomPhoto(room);
                  if (action == 'status') _changeRoomStatus(room);
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'photo',
                    child: Text('Upload or change photo'),
                  ),
                  const PopupMenuItem(
                    value: 'status',
                    child: Text('Change status'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
      if (_roomTypes.isNotEmpty) ...[
        const SizedBox(height: MobileSpacing.xs),
        const Text(
          'Room types',
          style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        for (final roomType in _roomTypes)
          Card(
            child: ListTile(
              title: Text(_string(roomType, 'name') ?? 'Room type'),
              subtitle: Text(
                'Capacity ${roomType['capacity'] ?? 0} · '
                'Rate ${roomType['baseRate'] ?? 0}',
              ),
            ),
          ),
      ],
    ],
  );

  Widget _buildHousekeeping() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    physics: const AlwaysScrollableScrollPhysics(),
    children: [
      FilledButton.icon(
        onPressed: _saving ? null : _createHousekeepingTask,
        icon: const Icon(Icons.add),
        label: const Text('Create housekeeping task'),
      ),
      const SizedBox(height: MobileSpacing.sm),
      if (_housekeeping.isEmpty)
        const _HotelEmpty(
          title: 'No housekeeping tasks',
          detail:
              'Create a room task or wait for a reservation to generate one.',
        )
      else
        for (final task in _housekeeping) ...[
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.cleaning_services_outlined,
                color: indigo,
              ),
              title: Text(
                'Room ${_string(task, 'roomNumber') ?? '—'}',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_string(task, 'priority') ?? 'Normal'} · '
                '${_string(task, 'status') ?? 'Unknown'}',
              ),
              trailing: IconButton(
                tooltip: 'Change task status',
                onPressed: _saving
                    ? null
                    : () => _changeHousekeepingStatus(task),
                icon: const Icon(Icons.tune_outlined),
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );
}

class _HotelSummary extends StatelessWidget {
  const _HotelSummary({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MobileSummaryRow(
    label: label,
    value: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
  );
}

class _HotelBanner extends StatelessWidget {
  const _HotelBanner({required this.message, required this.error});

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

class _HotelEmpty extends StatelessWidget {
  const _HotelEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.bed_outlined,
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

class _HotelError extends StatelessWidget {
  const _HotelError({required this.message, required this.onRetry});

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
