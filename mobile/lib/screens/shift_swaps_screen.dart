import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class ShiftSwapsScreen extends StatefulWidget {
  const ShiftSwapsScreen({
    super.key,
    required this.session,
    required this.venueId,
  });

  final MobileSession session;
  final String venueId;

  @override
  State<ShiftSwapsScreen> createState() => _ShiftSwapsScreenState();
}

class _ShiftSwapsScreenState extends State<ShiftSwapsScreen> {
  List<Map<String, dynamic>> _swaps = [];
  List<Map<String, dynamic>> _staff = [];
  List<Map<String, dynamic>> _assignments = [];
  String? _currentStaffId;
  String? _role;
  Object? _loadError;
  bool _loading = true;
  bool _busy = false;

  bool get _isManager => _role == 'Owner' || _role == 'Manager';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'auth/me',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'shift-swaps?page=1&pageSize=100',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'staff-members?page=1&pageSize=100',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': widget.venueId},
        ),
        hospitalityApi.getRows(
          'shift-assignments?page=1&pageSize=100',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {
            'venueId': widget.venueId,
            'from': DateTime.now().toUtc().toIso8601String(),
          },
        ),
      ]);
      if (!mounted) return;
      final identity = results[0];
      setState(() {
        _currentStaffId = _stringValue(identity, ['staffMemberId']);
        _role = _stringValue(identity, ['role']);
        _swaps = results[1] as List<Map<String, dynamic>>;
        _staff = results[2] as List<Map<String, dynamic>>;
        _assignments = results[3] as List<Map<String, dynamic>>;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error;
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> get _activeStaff => _staff
      .where(
        (member) =>
            _stringValue(member, ['employmentStatus']) == 'Active' &&
            _stringValue(member, ['id']) != null,
      )
      .toList();

  List<Map<String, dynamic>> get _eligibleAssignments {
    final activeIds = _activeStaff
        .map((member) => _stringValue(member, ['id']))
        .whereType<String>()
        .toSet();
    final now = DateTime.now();
    return _assignments.where((assignment) {
      final startsAt = DateTime.tryParse(
        _stringValue(assignment, ['startsAt']) ?? '',
      );
      final status = _stringValue(assignment, ['status']);
      final staffId = _stringValue(assignment, ['staffMemberId']);
      return startsAt != null &&
          startsAt.isAfter(now) &&
          (status == 'Scheduled' || status == 'Confirmed') &&
          staffId != null &&
          activeIds.contains(staffId) &&
          (_isManager || staffId == _currentStaffId);
    }).toList();
  }

  String? _staffName(String? staffId) {
    if (staffId == null) return null;
    for (final member in _staff) {
      if (_stringValue(member, ['id']) == staffId) {
        return [
          _stringValue(member, ['firstName']) ?? '',
          _stringValue(member, ['lastName']) ?? '',
        ].where((part) => part.isNotEmpty).join(' ');
      }
    }
    return null;
  }

  String? _assignmentLabel(String? assignmentId) {
    if (assignmentId == null) return null;
    for (final assignment in _assignments) {
      if (_stringValue(assignment, ['id']) == assignmentId) {
        final label = _stringValue(assignment, ['label']) ?? 'Shift';
        final startsAt = DateTime.tryParse(
          _stringValue(assignment, ['startsAt']) ?? '',
        );
        if (startsAt == null) return label;
        return '$label · ${MaterialLocalizations.of(context).formatShortDate(startsAt.toLocal())} '
            '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(startsAt.toLocal()))}';
      }
    }
    return null;
  }

  Future<void> _createSwap() async {
    final assignments = _eligibleAssignments;
    if (assignments.isEmpty) {
      _showMessage('No upcoming eligible shifts are available to swap.');
      return;
    }
    if (_activeStaff.length < 2) {
      _showMessage(
        'Add another active staff profile before requesting a swap.',
      );
      return;
    }

    String? selectedAssignmentId;
    var targetStaffId = '';
    final result = await showDialog<(String, String?)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Request shift swap'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selectedAssignmentId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Scheduled shift'),
                items: [
                  for (final assignment in assignments)
                    if (_stringValue(assignment, ['id']) case final id?)
                      DropdownMenuItem(
                        value: id,
                        child: Text(
                          '${_assignmentLabel(id) ?? 'Shift'} — '
                          '${_staffName(_stringValue(assignment, ['staffMemberId'])) ?? 'Staff'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                ],
                onChanged: (value) => setDialogState(() {
                  selectedAssignmentId = value;
                  targetStaffId = '';
                }),
              ),
              const SizedBox(height: MobileSpacing.sm),
              DropdownButtonFormField<String>(
                initialValue: targetStaffId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Target staff (optional)',
                ),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Any staff')),
                  for (final member in _activeStaff)
                    if (_stringValue(member, ['id']) case final id?)
                      if (id !=
                          _stringValue(
                            assignments
                                    .where(
                                      (assignment) =>
                                          _stringValue(assignment, ['id']) ==
                                          selectedAssignmentId,
                                    )
                                    .firstOrNull ??
                                const <String, dynamic>{},
                            ['staffMemberId'],
                          ))
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            _staffName(id) ?? 'Staff member',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                ],
                onChanged: (value) =>
                    setDialogState(() => targetStaffId = value ?? ''),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selectedAssignmentId == null
                  ? null
                  : () => Navigator.pop(context, (
                      selectedAssignmentId!,
                      targetStaffId.isEmpty ? null : targetStaffId,
                    )),
              child: const Text('Submit request'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;

    await _runAction('request shift swap', () async {
      await hospitalityApi.postJson(
        'shift-swaps',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'shiftAssignmentId': result.$1,
          'requestingStaffId': _stringValue(
            assignments.firstWhere(
              (assignment) => _stringValue(assignment, ['id']) == result.$1,
            ),
            ['staffMemberId'],
          ),
          if (result.$2 != null) 'targetStaffId': result.$2,
        },
      );
    }, successMessage: 'Swap request submitted.');
  }

  Future<void> _acceptSwap(Map<String, dynamic> swap) async {
    final id = _stringValue(swap, ['id']);
    final staffId = _currentStaffId;
    if (id == null || staffId == null) {
      _showMessage('Your account must be linked to a staff profile to accept.');
      return;
    }
    await _runAction('accept swap', () async {
      await hospitalityApi.postJson(
        'shift-swaps/$id/peer-accept',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'acceptingStaffId': staffId},
        body: const {},
      );
    }, successMessage: 'Swap accepted by peer.');
  }

  Future<String?> _chooseTargetStaff(String requestingStaffId) async {
    final staff = _activeStaff
        .where((member) => _stringValue(member, ['id']) != requestingStaffId)
        .toList();
    if (staff.isEmpty) return null;
    return showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Select target staff'),
        children: [
          for (final member in staff)
            if (_stringValue(member, ['id']) case final id?)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, id),
                child: Text(_staffName(id) ?? 'Staff member'),
              ),
        ],
      ),
    );
  }

  Future<void> _approveSwap(Map<String, dynamic> swap) async {
    final id = _stringValue(swap, ['id']);
    final managerId = _currentStaffId;
    if (id == null || managerId == null) {
      _showMessage(
        'Link your account to a staff profile before approving swaps.',
      );
      return;
    }
    var targetStaffId = _stringValue(swap, ['targetStaffId']);
    var targetWasSet = false;
    if (targetStaffId == null) {
      final requestingStaffId = _stringValue(swap, ['requestingStaffId']);
      if (requestingStaffId == null) {
        _showMessage(
          'The swap request is missing its requesting staff member.',
        );
        return;
      }
      targetStaffId = await _chooseTargetStaff(requestingStaffId);
      if (!mounted || targetStaffId == null) return;
      try {
        await hospitalityApi.putJson(
          'shift-swaps/$id',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {'targetStaffId': targetStaffId},
        );
        targetWasSet = true;
      } catch (error) {
        if (mounted) {
          _showMessage('Could not select swap recipient: $error');
        }
        return;
      }
    }
    await _runAction(
      'approve swap',
      () async {
        await hospitalityApi.postJson(
          'shift-swaps/$id/approve',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {'managerId': managerId},
        );
      },
      successMessage: 'Swap approved.',
      partialFailureMessage: targetWasSet
          ? 'Recipient selected, but approval failed'
          : null,
    );
  }

  Future<void> _rejectSwap(Map<String, dynamic> swap) async {
    final id = _stringValue(swap, ['id']);
    final managerId = _currentStaffId;
    if (id == null || managerId == null) {
      _showMessage(
        'Link your account to a staff profile before rejecting swaps.',
      );
      return;
    }
    final notes = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reject swap'),
        content: TextField(
          controller: notes,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Manager notes (optional)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      notes.dispose();
      return;
    }
    final managerNotes = notes.text.trim();
    notes.dispose();
    await _runAction('reject swap', () async {
      await hospitalityApi.postJson(
        'shift-swaps/$id/reject',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'managerId': managerId,
          if (managerNotes.isNotEmpty) 'notes': managerNotes,
        },
      );
    }, successMessage: 'Swap rejected.');
  }

  Future<void> _cancelSwap(Map<String, dynamic> swap) async {
    final id = _stringValue(swap, ['id']);
    if (id == null) return;
    await _runAction('cancel swap', () async {
      await hospitalityApi.postJson(
        'shift-swaps/$id/cancel',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
    }, successMessage: 'Swap cancelled.');
  }

  Future<void> _runAction(
    String action,
    Future<void> Function() run, {
    required String successMessage,
    String? partialFailureMessage,
  }) async {
    setState(() => _busy = true);
    try {
      await run();
      if (!mounted) return;
      _showMessage(successMessage);
      await _load();
    } on ApiFailure catch (error) {
      if (mounted) {
        _showMessage(
          partialFailureMessage == null
              ? error.message
              : '$partialFailureMessage: ${error.message}',
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          partialFailureMessage == null
              ? 'Could not $action: $error'
              : '$partialFailureMessage: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<Widget> _actionsFor(Map<String, dynamic> swap) {
    final status = _stringValue(swap, ['status']);
    final targetId = _stringValue(swap, ['targetStaffId']);
    final id = _stringValue(swap, ['id']);
    if (id == null) return const [];
    final actions = <Widget>[];
    if (status == 'PendingPeer' &&
        _currentStaffId != null &&
        (_currentStaffId == targetId || targetId == null) &&
        _currentStaffId != _stringValue(swap, ['requestingStaffId'])) {
      actions.add(
        TextButton(
          onPressed: _busy ? null : () => _acceptSwap(swap),
          child: const Text('Accept as me'),
        ),
      );
    }
    if (status == 'PendingPeer' || status == 'PendingManager') {
      actions.add(
        TextButton(
          onPressed: _busy ? null : () => _cancelSwap(swap),
          child: const Text('Cancel'),
        ),
      );
    }
    if (status == 'PendingManager' && _isManager) {
      actions
        ..add(
          TextButton(
            onPressed: _busy ? null : () => _approveSwap(swap),
            child: const Text('Approve'),
          ),
        )
        ..add(
          TextButton(
            onPressed: _busy ? null : () => _rejectSwap(swap),
            child: const Text('Reject'),
          ),
        );
    }
    return actions;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Shift swaps'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _loading || _busy ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _loading || _busy ? null : _createSwap,
      icon: const Icon(Icons.swap_horiz),
      label: const Text('Request swap'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _loadError != null
        ? _LoadError(error: _loadError!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: _swaps.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [
                      SizedBox(height: MobileLayout.compactPanelHeight),
                      Icon(
                        Icons.swap_horiz,
                        size: MobileIconSize.feature,
                        color: indigo,
                      ),
                      SizedBox(height: MobileSpacing.sm),
                      Center(
                        child: Text(
                          'No shift swap requests yet.',
                          style: TextStyle(
                            color: MobilePalette.alternateNeutralText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      SizedBox(height: MobileSpacing.xxsPlus),
                      Center(
                        child: Text(
                          'Create a request from an upcoming scheduled shift.',
                          style: TextStyle(color: MobilePalette.mutedText),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      MobileSpacing.md,
                      MobileSpacing.md,
                      MobileSpacing.md,
                      96,
                    ),
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: _swaps.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: MobileSpacing.xs),
                    itemBuilder: (context, index) {
                      final swap = _swaps[index];
                      final requester =
                          _staffName(
                            _stringValue(swap, ['requestingStaffId']),
                          ) ??
                          'Staff profile unavailable';
                      final targetId = _stringValue(swap, ['targetStaffId']);
                      final target = targetId == null
                          ? 'Any staff'
                          : _staffName(targetId) ?? 'Staff profile unavailable';
                      final assignment =
                          _assignmentLabel(
                            _stringValue(swap, ['shiftAssignmentId']),
                          ) ??
                          'Shift details unavailable';
                      final actions = _actionsFor(swap);
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(
                            MobileSpacing.fieldInset,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      assignment,
                                      style: const TextStyle(
                                        color: enamel,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  _StatusChip(
                                    _stringValue(swap, ['status']) ?? 'Unknown',
                                  ),
                                ],
                              ),
                              const SizedBox(height: MobileSpacing.xs),
                              Text('Requester: $requester'),
                              const SizedBox(height: MobileSpacing.tight),
                              Text('Target: $target'),
                              if (_stringValue(swap, ['managerNotes'])
                                  case final notes?)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: MobileSpacing.dense,
                                  ),
                                  child: Text(
                                    'Manager notes: $notes',
                                    style: const TextStyle(
                                      color: MobilePalette.alternateNeutralText,
                                    ),
                                  ),
                                ),
                              if (actions.isNotEmpty) ...[
                                const SizedBox(height: MobileSpacing.xs),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Wrap(
                                    alignment: WrapAlignment.end,
                                    spacing: MobileSpacing.xxs,
                                    children: actions,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip(this.status);

  final String status;

  @override
  Widget build(BuildContext context) {
    final background = switch (status) {
      'Approved' => MobilePalette.successSurfaceBright,
      'Rejected' || 'Cancelled' => MobilePalette.errorSurfaceBright,
      'PendingPeer' || 'PendingManager' => MobilePalette.warningSurface,
      _ => MobilePalette.neutralSurfaceLow,
    };
    final foreground = switch (status) {
      'Approved' => MobilePalette.successTextDark,
      'Rejected' || 'Cancelled' => MobilePalette.errorTextDark,
      'PendingPeer' || 'PendingManager' => MobilePalette.warningTextLow,
      _ => MobilePalette.alternateNeutralText,
    };
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MobileSpacing.xsPlus,
        vertical: MobileSpacing.dense,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(MobileRadius.tooltip),
      ),
      child: Text(
        status.replaceAllMapped(
          RegExp(r'([a-z])([A-Z])'),
          (match) => '${match[1]} ${match[2]}',
        ),
        style: TextStyle(
          color: foreground,
          fontSize: MobileTypography.caption,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_outlined,
            size: MobileIconSize.emptyState,
            color: indigo,
          ),
          const SizedBox(height: MobileSpacing.sm),
          const Text(
            'Could not load shift swaps',
            style: TextStyle(fontWeight: FontWeight.w700, color: enamel),
          ),
          const SizedBox(height: MobileSpacing.xxsPlus),
          Text(
            error.toString(),
            textAlign: TextAlign.center,
            style: const TextStyle(color: MobilePalette.alternateNeutralText),
          ),
          const SizedBox(height: MobileSpacing.sm),
          FilledButton.tonal(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}

String? _stringValue(dynamic record, List<String> keys) {
  if (record is! Map) return null;
  for (final key in keys) {
    final value = record[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }
  }
  return null;
}
