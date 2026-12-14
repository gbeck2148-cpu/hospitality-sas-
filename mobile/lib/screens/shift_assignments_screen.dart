import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

class ShiftAssignmentsScreen extends StatefulWidget {
  const ShiftAssignmentsScreen({
    super.key,
    required this.session,
    required this.venueId,
  });

  final MobileSession session;
  final String venueId;

  @override
  State<ShiftAssignmentsScreen> createState() => _ShiftAssignmentsScreenState();
}

class _ShiftAssignmentsScreenState extends State<ShiftAssignmentsScreen> {
  List<Map<String, dynamic>> _assignments = [];
  List<Map<String, dynamic>> _staff = [];
  List<Map<String, dynamic>> _shifts = [];
  String _search = '';
  String _statusFilter = 'All';
  int _page = 1;
  static const _pageSize = 10;
  bool _isManager = false;
  bool _loading = true;
  bool _assigning = false;
  String? _error;

  List<Map<String, dynamic>> get _activeStaff => _staff
      .where((member) => _value(member, 'employmentStatus') == 'Active')
      .toList();

  List<Map<String, dynamic>> get _filteredAssignments {
    final query = _search.trim().toLowerCase();
    return _assignments.where((assignment) {
      final status = _value(assignment, 'status') ?? '';
      if (_statusFilter != 'All' && status != _statusFilter) return false;
      if (query.isEmpty) return true;
      final staff = _staffMember(assignment);
      return [
        _value(assignment, 'label'),
        _value(assignment, 'status'),
        if (staff != null) _staffName(staff),
      ].whereType<String>().any((value) => value.toLowerCase().contains(query));
    }).toList();
  }

  List<Map<String, dynamic>> get _pageAssignments {
    final start = (_page - 1) * _pageSize;
    return _filteredAssignments.skip(start).take(_pageSize).toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final identity = await hospitalityApi.getJson(
        'auth/me',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (identity is! Map) {
        throw const FormatException('The account response is invalid.');
      }
      final role = _value(Map<String, dynamic>.from(identity), 'role');
      final isManager = role == 'Owner' || role == 'Manager';
      final requests = <Future<dynamic>>[
        hospitalityApi.getRows(
          'shift-assignments?page=1&pageSize=100',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': widget.venueId},
        ),
      ];
      if (isManager) {
        requests.addAll([
          hospitalityApi.getRows(
            'staff-members?page=1&pageSize=100',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
            query: {'venueId': widget.venueId},
          ),
          hospitalityApi.getRows(
            'operational-shifts?page=1&pageSize=100',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
            query: {'venueId': widget.venueId},
          ),
        ]);
      }
      final values = await Future.wait(requests);
      if (!mounted) return;
      setState(() {
        _isManager = isManager;
        _assignments = values[0] as List<Map<String, dynamic>>;
        _staff = isManager
            ? values[1] as List<Map<String, dynamic>>
            : <Map<String, dynamic>>[];
        _shifts = isManager
            ? values[2] as List<Map<String, dynamic>>
            : <Map<String, dynamic>>[];
        _page = 1;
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

  Future<void> _assignShift({String? initialStaffId}) async {
    if (!_isManager || _assigning) return;
    if (_activeStaff.isEmpty) {
      _showMessage('Add an active staff profile before assigning a shift.');
      return;
    }
    if (_shifts.isEmpty) {
      _showMessage('Create a shift template before assigning staff.');
      return;
    }
    String? staffId =
        _activeStaff.any((member) => _value(member, 'id') == initialStaffId)
        ? initialStaffId
        : null;
    String? shiftId;
    final selection = await showDialog<(String, String)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Assign a shift'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: staffId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Staff member'),
                items: [
                  for (final member in _activeStaff)
                    if (_value(member, 'id') case final id?)
                      DropdownMenuItem(
                        value: id,
                        child: Text(
                          _staffName(member),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                ],
                onChanged: (value) => setDialogState(() => staffId = value),
              ),
              const SizedBox(height: MobileSpacing.sm),
              DropdownButtonFormField<String>(
                initialValue: shiftId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Shift template'),
                items: [
                  for (final shift in _shifts)
                    if (_value(shift, 'id') case final id?)
                      DropdownMenuItem(
                        value: id,
                        child: Text(
                          '${_value(shift, 'label') ?? 'Shift'} · '
                          '${_formatDateTime(_value(shift, 'startsAt'))}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                ],
                onChanged: (value) => setDialogState(() => shiftId = value),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: staffId == null || shiftId == null
                  ? null
                  : () => Navigator.pop(context, (staffId!, shiftId!)),
              child: const Text('Assign'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selection == null) return;
    setState(() => _assigning = true);
    try {
      final response = await hospitalityApi.postJson(
        'shift-assignments',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'staffMemberId': selection.$1, 'shiftId': selection.$2},
      );
      if (!mounted) return;
      _showMessage(
        response is Map && response['overtimeWarning'] == true
            ? 'Shift assigned. Overtime warning detected.'
            : 'Shift assigned.',
      );
      await _load();
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _assigning = false);
    }
  }

  Future<void> _updateStatus(
    Map<String, dynamic> assignment,
    String status,
  ) async {
    final id = _value(assignment, 'id');
    if (id == null || !_isManager) return;
    setState(() => _assigning = true);
    try {
      await hospitalityApi.putJson(
        'shift-assignments/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'status': status},
      );
      if (!mounted) return;
      _showMessage(
        'Assignment marked ${status == 'NoShow' ? 'no-show' : status.toLowerCase()}.',
      );
      await _load();
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _assigning = false);
    }
  }

  Future<void> _cancelAssignment(Map<String, dynamic> assignment) async {
    final id = _value(assignment, 'id');
    if (id == null || !_isManager) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel shift assignment?'),
        content: const Text(
          'The assignment will remain in the history with a cancelled status.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep assignment'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel assignment'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _assigning = true);
    try {
      await hospitalityApi.postJson(
        'shift-assignments/$id/cancel',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      if (!mounted) return;
      _showMessage('Assignment cancelled.');
      await _load();
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _assigning = false);
    }
  }

  Map<String, dynamic>? _staffMember(Map<String, dynamic> assignment) {
    final id = _value(assignment, 'staffMemberId');
    if (id == null) return null;
    for (final member in _staff) {
      if (_value(member, 'id') == id) return member;
    }
    return null;
  }

  String _staffName(Map<String, dynamic> member) =>
      '${_value(member, 'firstName') ?? ''} ${_value(member, 'lastName') ?? ''}'
          .trim();

  String _formatDateTime(String? raw) {
    if (raw == null) return 'Time unavailable';
    final value = DateTime.tryParse(raw)?.toLocal();
    if (value == null) return 'Time unavailable';
    final localizations = MaterialLocalizations.of(context);
    return '${localizations.formatMediumDate(value)} · '
        '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(value))}';
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Shift assignments'),
      actions: [
        IconButton(
          tooltip: 'Refresh assignments',
          onPressed: _loading || _assigning ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: _isManager
        ? FloatingActionButton.extended(
            onPressed:
                _loading ||
                    _assigning ||
                    _activeStaff.isEmpty ||
                    _shifts.isEmpty
                ? null
                : _assignShift,
            icon: _assigning
                ? const SizedBox(
                    width: MobileSpacing.sectionTop,
                    height: MobileSpacing.sectionTop,
                    child: CircularProgressIndicator(
                      strokeWidth: MobileLayout.progressStrokeWidth,
                    ),
                  )
                : const Icon(Icons.add),
            label: Text(_assigning ? 'Saving…' : 'Assign shift'),
          )
        : null,
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _AssignmentError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              children: [
                Text(
                  _isManager
                      ? 'Assign active staff to a shift template and track each assignment.'
                      : 'Review your upcoming and previous shift assignments.',
                  style: const TextStyle(color: MobilePalette.mutedText),
                ),
                const SizedBox(height: MobileSpacing.fieldInset),
                TextField(
                  onChanged: (value) => setState(() {
                    _search = value;
                    _page = 1;
                  }),
                  decoration: const InputDecoration(
                    labelText: 'Search assignments',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: _statusFilter,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All statuses')),
                    DropdownMenuItem(
                      value: 'Scheduled',
                      child: Text('Scheduled'),
                    ),
                    DropdownMenuItem(
                      value: 'Confirmed',
                      child: Text('Confirmed'),
                    ),
                    DropdownMenuItem(
                      value: 'Completed',
                      child: Text('Completed'),
                    ),
                    DropdownMenuItem(value: 'NoShow', child: Text('No-show')),
                    DropdownMenuItem(
                      value: 'Cancelled',
                      child: Text('Cancelled'),
                    ),
                  ],
                  onChanged: (value) => setState(() {
                    _statusFilter = value ?? 'All';
                    _page = 1;
                  }),
                ),
                if (_isManager && _shifts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: MobileSpacing.sm),
                    child: Text(
                      'Create a shift template before assigning staff.',
                      style: TextStyle(color: MobilePalette.warningText),
                    ),
                  ),
                const SizedBox(height: MobileSpacing.fieldInset),
                Text(
                  'Current assignments (${_filteredAssignments.length})',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: enamel,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
                if (_assignments.isEmpty)
                  const _AssignmentEmpty(
                    title: 'No shift assignments',
                    detail:
                        'Assignments will appear here once they are scheduled.',
                  )
                else if (_filteredAssignments.isEmpty)
                  const _AssignmentEmpty(
                    title: 'No matching assignments',
                    detail: 'Change the search or status filter.',
                  )
                else
                  for (final assignment in _pageAssignments) ...[
                    _assignmentCard(assignment),
                    const SizedBox(height: MobileSpacing.xs),
                  ],
                if (_filteredAssignments.length > _pageSize) _pagination(),
                if (_isManager) ...[
                  const SizedBox(height: MobileSpacing.sectionTop),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text('Active staff (${_activeStaff.length})'),
                    children: _activeStaff.isEmpty
                        ? [
                            const Padding(
                              padding: EdgeInsets.all(MobileSpacing.md),
                              child: Text('No active staff at this venue.'),
                            ),
                          ]
                        : [
                            for (final member in _activeStaff)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: CircleAvatar(
                                  backgroundColor: MobilePalette.infoSurface,
                                  child: Text(
                                    _staffName(member).isEmpty
                                        ? '?'
                                        : _staffName(member)[0].toUpperCase(),
                                    style: const TextStyle(color: indigo),
                                  ),
                                ),
                                title: Text(_staffName(member)),
                                subtitle: Text(
                                  _value(member, 'employmentType') ?? '',
                                ),
                                trailing: IconButton(
                                  tooltip:
                                      'Assign shift to ${_staffName(member)}',
                                  onPressed: _assigning || _shifts.isEmpty
                                      ? null
                                      : () => _assignShift(
                                          initialStaffId: _value(member, 'id'),
                                        ),
                                  icon: const Icon(Icons.add_task_outlined),
                                ),
                              ),
                          ],
                  ),
                ],
              ],
            ),
          ),
  );

  Widget _assignmentCard(Map<String, dynamic> assignment) {
    final staff = _staffMember(assignment);
    final status = _value(assignment, 'status') ?? 'Unknown';
    final id = _value(assignment, 'id');
    final canChange =
        _isManager && (status == 'Scheduled' || status == 'Confirmed');
    return Card(
      child: ExpansionTile(
        leading: Icon(
          Icons.assignment_ind_outlined,
          color: status == 'Completed' ? teal : indigo,
        ),
        title: Text(
          _value(assignment, 'label') ?? 'Shift unavailable',
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${staff == null ? 'Staff profile unavailable' : _staffName(staff)}'
          ' · ${_formatDateTime(_value(assignment, 'startsAt'))}'
          ' · $status',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          _AssignmentDetail(
            label: 'Ends',
            value: _formatDateTime(_value(assignment, 'endsAt')),
          ),
          _AssignmentDetail(label: 'Status', value: status),
          if (canChange && id != null)
            Wrap(
              spacing: MobileSpacing.xs,
              children: [
                OutlinedButton(
                  onPressed: _assigning
                      ? null
                      : () => _updateStatus(assignment, 'Completed'),
                  child: const Text('Complete'),
                ),
                OutlinedButton(
                  onPressed: _assigning
                      ? null
                      : () => _updateStatus(assignment, 'NoShow'),
                  child: const Text('No-show'),
                ),
                TextButton(
                  onPressed: _assigning
                      ? null
                      : () => _cancelAssignment(assignment),
                  child: const Text('Cancel'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _pagination() => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        'Page $_page of ${(_filteredAssignments.length / _pageSize).ceil()}',
        style: const TextStyle(color: MobilePalette.mutedText),
      ),
      Row(
        children: [
          IconButton(
            tooltip: 'Previous page',
            onPressed: _page > 1 ? () => setState(() => _page--) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: 'Next page',
            onPressed: _page * _pageSize < _filteredAssignments.length
                ? () => setState(() => _page++)
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    ],
  );
}

class _AssignmentDetail extends StatelessWidget {
  const _AssignmentDetail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MobileSummaryRow(
    label: label,
    value: Text(value),
    padding: const EdgeInsets.only(bottom: MobileSpacing.xs),
  );
}

class _AssignmentEmpty extends StatelessWidget {
  const _AssignmentEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xxlCompact),
    child: Column(
      children: [
        const Icon(
          Icons.assignment_outlined,
          size: MobileIconSize.feature,
          color: MobilePalette.mutedText,
        ),
        const SizedBox(height: MobileSpacing.xs),
        Text(
          title,
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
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

class _AssignmentError extends StatelessWidget {
  const _AssignmentError({required this.message, required this.onRetry});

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

String? _value(Map<String, dynamic> record, String key) {
  final value = record[key];
  if (value == null) return null;
  return value.toString();
}
