import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/time_clock_entry.dart';
import '../ui/mobile_theme.dart';

class TimeClockScreen extends StatefulWidget {
  const TimeClockScreen({
    super.key,
    required this.session,
    required this.venueId,
  });

  final MobileSession session;
  final String venueId;

  @override
  State<TimeClockScreen> createState() => _TimeClockScreenState();
}

class _TimeClockScreenState extends State<TimeClockScreen> {
  List<Map<String, dynamic>> _staff = [];
  List<TimeClockEntry> _entries = [];
  String? _currentStaffId;
  String? _selectedStaffId;
  bool _isManager = false;
  bool _loading = true;
  bool _needsStaffProfile = false;
  bool _showHistory = false;
  String? _loadError;
  String? _busyAction;
  DateTimeRange _approvalRange = _defaultApprovalRange();

  static DateTimeRange _defaultApprovalRange() {
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day - 7);
    final end = DateTime(today.year, today.month, today.day);
    return DateTimeRange(start: start, end: end);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool showLoading = true}) async {
    if (!mounted) return;
    setState(() {
      if (showLoading) _loading = true;
      _loadError = null;
    });
    try {
      final identity = await hospitalityApi.getJson(
        'auth/me',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      final role = _value(identity, ['role']);
      final currentStaffId = _value(identity, ['staffMemberId']);
      final isManager = role == 'Owner' || role == 'Manager';
      if (!isManager && currentStaffId == null) {
        if (!mounted) return;
        setState(() {
          _currentStaffId = null;
          _isManager = false;
          _needsStaffProfile = true;
          _staff = [];
          _entries = [];
          _loading = false;
        });
        return;
      }

      final results = await Future.wait<dynamic>([
        hospitalityApi.getRows(
          'time-clock?page=1&pageSize=100',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': widget.venueId},
        ),
        if (isManager)
          hospitalityApi.getRows(
            'staff-members?page=1&pageSize=100',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
            query: {'venueId': widget.venueId},
          ),
      ]);
      final entries = (results.first as List<Map<String, dynamic>>)
          .map(TimeClockEntry.fromJson)
          .toList();
      final staff = isManager
          ? results[1] as List<Map<String, dynamic>>
          : <Map<String, dynamic>>[];
      final activeIds = staff
          .where(_isActiveStaff)
          .map((member) => _value(member, ['id']))
          .whereType<String>()
          .toSet();

      if (!mounted) return;
      setState(() {
        _currentStaffId = currentStaffId;
        _isManager = isManager;
        _needsStaffProfile = false;
        _entries = entries;
        _staff = staff;
        _selectedStaffId = isManager
            ? activeIds.contains(_selectedStaffId)
                  ? _selectedStaffId
                  : activeIds.contains(currentStaffId)
                  ? currentStaffId
                  : null
            : currentStaffId;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error.toString();
        _loading = false;
      });
    }
  }

  bool _isActiveStaff(Map<String, dynamic> member) =>
      _value(member, ['employmentStatus', 'status']) == 'Active';

  List<Map<String, dynamic>> get _activeStaff =>
      _staff.where(_isActiveStaff).toList();

  List<TimeClockEntry> get _openEntries =>
      _entries.where((entry) => entry.isOpen).toList();

  String? _staffName(String staffMemberId) {
    for (final member in _staff) {
      if (_value(member, ['id']) == staffMemberId) {
        final firstName = _value(member, ['firstName']) ?? '';
        final lastName = _value(member, ['lastName']) ?? '';
        final name = '$firstName $lastName'.trim();
        if (name.isNotEmpty) return name;
      }
    }
    return staffMemberId.length > 8
        ? staffMemberId.substring(0, 8)
        : staffMemberId;
  }

  TimeClockEntry? _openEntryFor(String staffMemberId) {
    for (final entry in _openEntries) {
      if (entry.staffMemberId == staffMemberId) return entry;
    }
    return null;
  }

  Future<Position> _currentPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw StateError('Turn on device location services before clocking in.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw StateError('Allow location access to record a clock-in.');
    }
    if (permission == LocationPermission.deniedForever) {
      throw StateError(
        'Location access is blocked. Enable it in your device settings to clock in.',
      );
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
  }

  Future<void> _clockIn(String staffMemberId) async {
    await _runAction('clock-in-$staffMemberId', () async {
      final position = await _currentPosition();
      final response = await hospitalityApi.postJson(
        'time-clock/clock-in',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'staffMemberId': staffMemberId,
          'venueId': widget.venueId,
          'latitude': position.latitude,
          'longitude': position.longitude,
        },
      );
      final verified = response is Map && response['geofenceVerified'] == true;
      return verified
          ? 'Clocked in. Your location is within the venue geofence.'
          : 'Clocked in, but your location could not be verified against the venue geofence.';
    });
  }

  Future<void> _clockOut(String staffMemberId) async {
    await _runAction('clock-out-$staffMemberId', () async {
      await hospitalityApi.postJson(
        'time-clock/clock-out',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'staffMemberId': staffMemberId},
      );
      return 'Clocked out successfully.';
    });
  }

  Future<void> _setBreak(String staffMemberId, {required bool start}) async {
    final action = start ? 'break-start' : 'break-end';
    await _runAction('$action-$staffMemberId', () async {
      await hospitalityApi.postJson(
        'time-clock/$action',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'staffMemberId': staffMemberId},
      );
      return start ? 'Break started.' : 'Break ended.';
    });
  }

  Future<void> _approveEntries() async {
    final managerId = _currentStaffId;
    if (managerId == null) {
      _showMessage(
        'Link your account to a staff profile before approving entries.',
      );
      return;
    }
    final from = DateTime(
      _approvalRange.start.year,
      _approvalRange.start.month,
      _approvalRange.start.day,
    );
    final toExclusive = DateTime(
      _approvalRange.end.year,
      _approvalRange.end.month,
      _approvalRange.end.day + 1,
    );
    await _runAction('approve', () async {
      final response = await hospitalityApi.postJson(
        'time-clock/approve',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': widget.venueId,
          'from': from.toUtc().toIso8601String(),
          'to': toExclusive.toUtc().toIso8601String(),
        },
      );
      final count = response is Map && response['approvedCount'] is num
          ? (response['approvedCount'] as num).toInt()
          : null;
      if (count == null) {
        throw const FormatException(
          'The approval endpoint returned an invalid response.',
        );
      }
      return 'Approved $count completed ${count == 1 ? 'entry' : 'entries'}.';
    });
  }

  Future<void> _runAction(
    String action,
    Future<String> Function() request,
  ) async {
    if (_busyAction != null) return;
    setState(() => _busyAction = action);
    try {
      final message = await request();
      await _load(showLoading: false);
      if (mounted) _showMessage(message);
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _chooseApprovalRange() async {
    final today = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: MobileDateBounds.earliest(),
      lastDate: DateTime(today.year, today.month, today.day),
      initialDateRange: _approvalRange,
      helpText: 'Select time-entry approval range',
    );
    if (range != null && mounted) {
      setState(() => _approvalRange = range);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Time Clock'),
      actions: [
        IconButton(
          tooltip: 'Refresh time entries',
          onPressed: _loading || _busyAction != null ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _loadError != null
        ? _LoadError(message: _loadError!, onRetry: _load)
        : _needsStaffProfile
        ? const _StaffProfileRequired()
        : RefreshIndicator(
            onRefresh: () => _load(showLoading: false),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                MobileSpacing.sectionTop,
                MobileSpacing.sectionTop,
                MobileSpacing.sectionTop,
                MobileSpacing.xlPlus,
              ),
              children: [
                _clockInSection(),
                if (_isManager) ...[
                  const SizedBox(height: MobileSpacing.fieldInset),
                  _approvalSection(),
                ],
                if (_isManager) ...[
                  const SizedBox(height: MobileSpacing.fieldInset),
                  _activeStaffSection(),
                ],
                const SizedBox(height: MobileSpacing.lg),
                _openEntriesSection(),
                const SizedBox(height: MobileSpacing.lg),
                _historySection(),
              ],
            ),
          ),
  );

  Widget _clockInSection() => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Clock in',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: enamel,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: MobileSpacing.fieldInset),
          if (_isManager)
            DropdownButtonFormField<String>(
              initialValue: _selectedStaffId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Staff member',
                prefixIcon: Icon(Icons.person_outline),
              ),
              items: [
                for (final member in _activeStaff)
                  if (_value(member, ['id']) case final id?)
                    DropdownMenuItem(
                      value: id,
                      child: Text(_staffName(id) ?? 'Staff member'),
                    ),
              ],
              onChanged: _busyAction == null
                  ? (value) => setState(() => _selectedStaffId = value)
                  : null,
            )
          else
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Staff member',
                prefixIcon: Icon(Icons.person_outline),
              ),
              child: Text(widget.session.email),
            ),
          const SizedBox(height: MobileSpacing.sm),
          Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                size: MobileIconSize.small,
                color: teal,
              ),
              const SizedBox(width: MobileSpacing.xs),
              const Expanded(
                child: Text(
                  'Clock-in uses your current location for the 150 m geofence check.',
                  style: TextStyle(
                    color: MobilePalette.alternateNeutralText,
                    height: MobileTypography.bodyLineHeight,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: MobileSpacing.fieldInset),
          Builder(
            builder: (context) {
              final selectedStaffId = _selectedStaffId;
              final alreadyClockedIn =
                  selectedStaffId != null &&
                  _openEntryFor(selectedStaffId) != null;
              return SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed:
                      selectedStaffId == null ||
                          alreadyClockedIn ||
                          _busyAction != null
                      ? null
                      : () => _clockIn(selectedStaffId),
                  icon: _busyAction?.startsWith('clock-in-') == true
                      ? const SizedBox(
                          width: MobileLayout.inlineProgressIndicatorSize,
                          height: MobileLayout.inlineProgressIndicatorSize,
                          child: CircularProgressIndicator(
                            strokeWidth: MobileLayout.progressStrokeWidth,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.login),
                  label: Text(
                    _busyAction?.startsWith('clock-in-') == true
                        ? 'Getting location…'
                        : alreadyClockedIn
                        ? 'Already clocked in'
                        : 'Clock in',
                  ),
                ),
              );
            },
          ),
          if (_isManager && _activeStaff.isEmpty) ...[
            const SizedBox(height: MobileSpacing.buttonVertical),
            const Text(
              'No active staff profiles are available at this venue.',
              style: TextStyle(color: MobilePalette.mutedText),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _approvalSection() => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Approve completed entries',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: enamel,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: MobileSpacing.xxsPlus),
          const Text(
            'Approval applies to completed, unapproved entries in this date range.',
            style: TextStyle(
              color: MobilePalette.alternateNeutralText,
              height: MobileTypography.bodyLineHeight,
            ),
          ),
          const SizedBox(height: MobileSpacing.buttonVertical),
          OutlinedButton.icon(
            onPressed: _busyAction == null ? _chooseApprovalRange : null,
            icon: const Icon(Icons.date_range_outlined),
            label: Text(_rangeLabel(_approvalRange)),
          ),
          const SizedBox(height: MobileSpacing.xs),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busyAction == null && _currentStaffId != null
                  ? _approveEntries
                  : null,
              icon: const Icon(Icons.verified_outlined),
              label: Text(
                _busyAction == 'approve' ? 'Approving…' : 'Approve entries',
              ),
            ),
          ),
          if (_currentStaffId == null) ...[
            const SizedBox(height: MobileSpacing.xs),
            const Text(
              'Link your account to a staff profile to approve entries.',
              style: TextStyle(color: MobilePalette.warningText),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _activeStaffSection() => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        MobileSpacing.md,
        MobileSpacing.mdCompact,
        MobileSpacing.md,
        MobileSpacing.xxs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Active staff · ${_activeStaff.length}',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: enamel,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (_activeStaff.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: MobileSpacing.fieldInset),
              child: Text(
                'There are no active staff profiles at this venue.',
                style: TextStyle(color: MobilePalette.mutedText),
              ),
            )
          else
            for (final member in _activeStaff)
              if (_value(member, ['id']) case final id?) _staffRow(id, member),
        ],
      ),
    ),
  );

  Widget _staffRow(String id, Map<String, dynamic> member) {
    final entry = _openEntryFor(id);
    final onBreak = entry?.isOnBreak == true;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xsPlus),
      child: Row(
        children: [
          CircleAvatar(
            radius: MobileLayout.staffInitialAvatarRadius,
            backgroundColor: MobilePalette.infoSurface,
            foregroundColor: indigo,
            child: Text(
              (_value(member, ['firstName'])?.characters.firstOrNull ?? 'S')
                  .toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: MobileSpacing.buttonVertical),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _staffName(id) ?? 'Staff member',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  entry == null
                      ? 'Not clocked in'
                      : onBreak
                      ? 'On break'
                      : 'Clocked in · ${_formatTime(entry.clockInTime)}',
                  style: const TextStyle(
                    color: MobilePalette.mutedText,
                    fontSize: MobileTypography.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          if (entry == null)
            TextButton(
              onPressed: _busyAction == null ? () => _clockIn(id) : null,
              child: const Text('Clock in'),
            )
          else
            PopupMenuButton<String>(
              tooltip: 'Time clock actions',
              enabled: _busyAction == null,
              onSelected: (action) {
                if (action == 'break-start') {
                  _setBreak(id, start: true);
                } else if (action == 'break-end') {
                  _setBreak(id, start: false);
                } else {
                  _clockOut(id);
                }
              },
              itemBuilder: (context) => [
                if (!entry.isOnBreak)
                  const PopupMenuItem(
                    value: 'break-start',
                    child: Text('Start break'),
                  ),
                if (entry.isOnBreak)
                  const PopupMenuItem(
                    value: 'break-end',
                    child: Text('End break'),
                  ),
                const PopupMenuItem(
                  value: 'clock-out',
                  child: Text('Clock out'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _openEntriesSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Currently clocked in · ${_openEntries.length}',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: MobileSpacing.xs),
      if (_openEntries.isEmpty)
        const _InlineNotice(
          icon: Icons.schedule_outlined,
          message: 'No one is currently clocked in at this venue.',
        )
      else
        for (final entry in _openEntries) _openEntryCard(entry),
    ],
  );

  Widget _openEntryCard(TimeClockEntry entry) {
    final elapsed = entry.elapsedAt(DateTime.now());
    final canAct = _isManager || entry.staffMemberId == _currentStaffId;
    return Card(
      margin: const EdgeInsets.only(bottom: MobileSpacing.xs),
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.fieldInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _staffName(entry.staffMemberId) ?? 'Staff member',
                    style: const TextStyle(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _StatusChip(
                  label: entry.isOnBreak ? 'On break' : 'Clocked in',
                  color: entry.isOnBreak ? amber : teal,
                ),
              ],
            ),
            const SizedBox(height: MobileSpacing.xs),
            Text(
              'Since ${_formatDateTime(entry.clockInTime)} · ${_durationLabel(elapsed)}',
              style: const TextStyle(
                color: MobilePalette.alternateNeutralText,
                fontSize: MobileTypography.body,
              ),
            ),
            const SizedBox(height: MobileSpacing.dense),
            Row(
              children: [
                Icon(
                  entry.isGeofenceVerified
                      ? Icons.verified_outlined
                      : Icons.location_off_outlined,
                  size: MobileIconSize.tiny,
                  color: entry.isGeofenceVerified
                      ? teal
                      : MobilePalette.warningText,
                ),
                const SizedBox(width: MobileSpacing.dense),
                Text(
                  entry.isGeofenceVerified
                      ? 'Location verified'
                      : 'Location needs review',
                  style: TextStyle(
                    color: entry.isGeofenceVerified
                        ? MobilePalette.successText
                        : MobilePalette.warningTextStrong,
                    fontSize: MobileTypography.bodySmall,
                  ),
                ),
              ],
            ),
            if (canAct) ...[
              const SizedBox(height: MobileSpacing.buttonVertical),
              Wrap(
                spacing: MobileSpacing.xs,
                runSpacing: MobileSpacing.xxs,
                children: [
                  if (!entry.isOnBreak)
                    OutlinedButton.icon(
                      onPressed: _busyAction == null
                          ? () => _setBreak(entry.staffMemberId, start: true)
                          : null,
                      icon: const Icon(
                        Icons.coffee_outlined,
                        size: MobileIconSize.compact,
                      ),
                      label: const Text('Start break'),
                    ),
                  if (entry.isOnBreak)
                    OutlinedButton.icon(
                      onPressed: _busyAction == null
                          ? () => _setBreak(entry.staffMemberId, start: false)
                          : null,
                      icon: const Icon(
                        Icons.play_circle_outline,
                        size: MobileIconSize.compact,
                      ),
                      label: const Text('End break'),
                    ),
                  TextButton.icon(
                    onPressed: _busyAction == null
                        ? () => _clockOut(entry.staffMemberId)
                        : null,
                    icon: const Icon(
                      Icons.logout,
                      size: MobileIconSize.compact,
                    ),
                    label: const Text('Clock out'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _historySection() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              'Time clock history',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: enamel,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _showHistory = !_showHistory),
            child: Text(_showHistory ? 'Hide' : 'Show'),
          ),
        ],
      ),
      if (_showHistory)
        if (_entries.isEmpty)
          const _InlineNotice(
            icon: Icons.history,
            message: 'No time clock entries are available for this venue.',
          )
        else
          for (final entry in _entries.take(50)) _historyEntry(entry),
    ],
  );

  Widget _historyEntry(TimeClockEntry entry) {
    final status = entry.isOpen ? 'Active' : 'Completed';
    final approval = entry.approvedAt != null
        ? 'Approved'
        : entry.isOpen
        ? 'Not applicable'
        : 'Pending';
    return Card(
      margin: const EdgeInsets.only(bottom: MobileSpacing.xs),
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.smPlus),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _staffName(entry.staffMemberId) ?? 'Staff member',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                _StatusChip(
                  label: status,
                  color: entry.isOpen ? teal : MobilePalette.mutedText,
                ),
              ],
            ),
            const SizedBox(height: MobileSpacing.compact),
            Text(
              'In ${_formatDateTime(entry.clockInTime)}'
              '${entry.clockOutTime == null ? ' · Not clocked out' : '\nOut ${_formatDateTime(entry.clockOutTime!)}'}',
              style: const TextStyle(
                color: MobilePalette.alternateNeutralText,
                height: MobileTypography.readableLineHeight,
              ),
            ),
            const SizedBox(height: MobileSpacing.xxsPlus),
            Wrap(
              spacing: MobileSpacing.xs,
              runSpacing: MobileSpacing.xxsPlus,
              children: [
                _StatusChip(
                  label: approval,
                  color: entry.approvedAt != null
                      ? teal
                      : MobilePalette.mutedText,
                ),
                _StatusChip(
                  label: entry.isGeofenceVerified
                      ? 'Location verified'
                      : 'Location unverified',
                  color: entry.isGeofenceVerified ? teal : amber,
                ),
                if (entry.isOnBreak)
                  const _StatusChip(label: 'On break', color: amber),
                if (entry.hasTakenBreak)
                  const _StatusChip(label: 'Break taken', color: indigo),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _rangeLabel(DateTimeRange range) {
    final localizations = MaterialLocalizations.of(context);
    final from = localizations.formatShortDate(range.start);
    final to = localizations.formatShortDate(range.end);
    return '$from – $to';
  }

  String _formatTime(DateTime value) => MaterialLocalizations.of(
    context,
  ).formatTimeOfDay(TimeOfDay.fromDateTime(value.toLocal()));

  String _formatDateTime(DateTime value) {
    final local = value.toLocal();
    final localizations = MaterialLocalizations.of(context);
    return '${localizations.formatMediumDate(local)} · '
        '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  }

  String _durationLabel(Duration duration) {
    final minutes = duration.inMinutes;
    if (minutes < 60) return '${minutes}m';
    return '${minutes ~/ 60}h ${minutes % 60}m';
  }
}

String? _value(dynamic row, List<String> keys) {
  if (row is! Map) return null;
  for (final key in keys) {
    final value = row[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }
  }
  return null;
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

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
            Icons.sync_problem_outlined,
            color: MobilePalette.errorText,
          ),
          const SizedBox(height: MobileSpacing.buttonVertical),
          const Text(
            'Time clock data could not be loaded.',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.dense),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: MobileSpacing.sm),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

class _StaffProfileRequired extends StatelessWidget {
  const _StaffProfileRequired();

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(MobileSpacing.xl),
      child: _InlineNotice(
        icon: Icons.person_outline,
        message:
            'Link your account to a staff profile before using the time clock.',
      ),
    ),
  );
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    decoration: BoxDecoration(
      color: MobilePalette.neutralSurfaceMedium,
      borderRadius: BorderRadius.circular(MobileRadius.compactPlus),
      border: Border.all(color: line),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: MobileIconSize.smallPlus, color: enamel),
        const SizedBox(width: MobileSpacing.xsPlus),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(
              color: ink,
              height: MobileTypography.bodyLineHeight,
            ),
          ),
        ),
      ],
    ),
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: MobileSpacing.xsPlus,
      vertical: MobileSpacing.dense,
    ),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.13),
      borderRadius: BorderRadius.circular(MobileRadius.dialog),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: color == amber ? MobilePalette.warningTextStrong : color,
        fontSize: MobileTypography.caption,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
