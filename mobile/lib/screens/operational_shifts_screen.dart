import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/operational_shift_payload.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

class OperationalShiftsScreen extends StatefulWidget {
  const OperationalShiftsScreen({
    super.key,
    required this.session,
    required this.venueId,
  });

  final MobileSession session;
  final String venueId;

  @override
  State<OperationalShiftsScreen> createState() =>
      _OperationalShiftsScreenState();
}

class _OperationalShiftsScreenState extends State<OperationalShiftsScreen> {
  List<Map<String, dynamic>> _shifts = [];
  List<Map<String, dynamic>> _roles = [];
  String _search = '';
  int _page = 1;
  static const _pageSize = 10;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _roleError;

  List<Map<String, dynamic>> get _filteredShifts {
    final query = _search.trim().toLowerCase();
    if (query.isEmpty) return _shifts;
    return _shifts.where((shift) {
      final values = [
        _value(shift, 'label'),
        _value(shift, 'requiredOperationalRoleName'),
      ];
      return values.whereType<String>().any(
        (value) => value.toLowerCase().contains(query),
      );
    }).toList();
  }

  List<Map<String, dynamic>> get _pageShifts {
    final start = (_page - 1) * _pageSize;
    return _filteredShifts.skip(start).take(_pageSize).toList();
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
    final rolesRequest = () async {
      try {
        return (
          roles: await hospitalityApi.getRows(
            'staff-members/operational-roles',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
          ),
          error: null as String?,
        );
      } catch (error) {
        return (roles: <Map<String, dynamic>>[], error: error.toString());
      }
    }();
    try {
      final shifts = await hospitalityApi.getRows(
        'operational-shifts?page=1&pageSize=100',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'venueId': widget.venueId},
      );
      final roleResult = await rolesRequest;
      if (!mounted) return;
      setState(() {
        _shifts = shifts;
        _roles = roleResult.roles;
        _roleError = roleResult.error;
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

  Future<DateTime?> _pickDateTime(
    BuildContext context,
    DateTime initial,
  ) async {
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: MobileDateBounds.earliest(),
      lastDate: MobileDateBounds.latest(),
    );
    if (date == null || !context.mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _editShift([Map<String, dynamic>? shift]) async {
    if (_saving) return;
    final label = TextEditingController(text: _value(shift ?? {}, 'label'));
    final headcount = TextEditingController(
      text: _value(shift ?? {}, 'requiredHeadcount') ?? '1',
    );
    final startsAt =
        DateTime.tryParse(_value(shift ?? {}, 'startsAt') ?? '')?.toLocal() ??
        DateTime.now().add(const Duration(hours: 1));
    final endsAt =
        DateTime.tryParse(_value(shift ?? {}, 'endsAt') ?? '')?.toLocal() ??
        startsAt.add(const Duration(hours: 2));
    var start = startsAt;
    var end = endsAt;
    var roleId = _value(shift ?? {}, 'requiredOperationalRoleId') ?? '';
    final values = await showDialog<_ShiftFormValues>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          scrollable: true,
          title: Text(shift == null ? 'New shift template' : 'Edit shift'),
          content: SizedBox(
            width: MobileLayout.dialogWidth(context),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: label,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'Shift label',
                    hintText: 'e.g. Friday dinner service',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
                OutlinedButton.icon(
                  onPressed: () async {
                    final value = await _pickDateTime(context, start);
                    if (value != null) setDialogState(() => start = value);
                  },
                  icon: const Icon(Icons.play_arrow_outlined),
                  label: Text('Starts · ${_formatDateTime(context, start)}'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final value = await _pickDateTime(context, end);
                    if (value != null) setDialogState(() => end = value);
                  },
                  icon: const Icon(Icons.stop_outlined),
                  label: Text('Ends · ${_formatDateTime(context, end)}'),
                ),
                TextField(
                  controller: headcount,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Required headcount',
                    hintText: 'At least 1',
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: roleId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Required operational role',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('No role requirement'),
                    ),
                    if (roleId.isNotEmpty &&
                        !_roles.any((role) => _value(role, 'id') == roleId))
                      DropdownMenuItem(
                        value: roleId,
                        enabled: false,
                        child: Text(
                          _value(shift ?? {}, 'requiredOperationalRoleName') ??
                              'Current role unavailable',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    for (final role in _roles)
                      if (_value(role, 'id') case final id?)
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            _value(role, 'name') ?? 'Operational role',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  ],
                  onChanged: _roleError == null
                      ? (value) => setDialogState(() => roleId = value ?? '')
                      : null,
                ),
                const SizedBox(height: MobileSpacing.xxs),
                Text(
                  _roleError == null
                      ? 'Only staff with this qualification can be assigned.'
                      : 'Operational roles could not be loaded: $_roleError',
                  style: TextStyle(
                    color: _roleError == null
                        ? MobilePalette.mutedText
                        : MobilePalette.errorText,
                    fontSize: MobileTypography.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                _ShiftFormValues(
                  label: label.text,
                  startsAt: start,
                  endsAt: end,
                  headcount: headcount.text,
                  requiredRoleId: roleId,
                ),
              ),
              child: Text(shift == null ? 'Create template' : 'Save changes'),
            ),
          ],
        ),
      ),
    );
    label.dispose();
    headcount.dispose();
    if (values == null || !mounted) return;

    try {
      final payload = shift == null
          ? createOperationalShiftPayload(
              venueId: widget.venueId,
              label: values.label,
              startsAt: values.startsAt,
              endsAt: values.endsAt,
              requiredHeadcount: values.headcount,
              requiredOperationalRoleId: values.requiredRoleId,
            )
          : updateOperationalShiftPayload(
              label: values.label,
              startsAt: values.startsAt,
              endsAt: values.endsAt,
              requiredHeadcount: values.headcount,
              requiredOperationalRoleId: values.requiredRoleId,
            );
      setState(() => _saving = true);
      if (shift == null) {
        await hospitalityApi.postJson(
          'operational-shifts',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: payload,
        );
      } else {
        final id = _value(shift, 'id');
        if (id == null) {
          throw const ApiFailure('The selected shift template has no ID.');
        }
        await hospitalityApi.putJson(
          'operational-shifts/$id',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: payload,
        );
      }
      if (!mounted) return;
      _showMessage(shift == null ? 'Shift template created.' : 'Shift saved.');
      await _load();
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteShift(Map<String, dynamic> shift) async {
    final id = _value(shift, 'id');
    if (id == null || _saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete shift template?'),
        content: Text(
          'Delete “${_value(shift, 'label') ?? 'this shift'}”? Templates with assignment history cannot be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep template'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await hospitalityApi.deleteJson(
        'operational-shifts/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (!mounted) return;
      _showMessage('Shift template deleted.');
      await _load();
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _formatDateTime(BuildContext context, DateTime dateTime) {
    final localizations = MaterialLocalizations.of(context);
    final date = localizations.formatMediumDate(dateTime);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(dateTime),
    );
    return '$date, $time';
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Shift templates'),
      actions: [
        IconButton(
          tooltip: 'Refresh shifts',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _loading || _saving ? null : () => _editShift(),
      icon: _saving
          ? const SizedBox(
              width: MobileSpacing.sectionTop,
              height: MobileSpacing.sectionTop,
              child: CircularProgressIndicator(
                strokeWidth: MobileLayout.progressStrokeWidth,
              ),
            )
          : const Icon(Icons.add),
      label: Text(_saving ? 'Saving…' : 'New template'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _ShiftError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              children: [
                Text(
                  'Create venue shifts with times and staffing targets, then assign staff from Shift assignments.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: MobilePalette.mutedText,
                  ),
                ),
                const SizedBox(height: MobileSpacing.fieldInset),
                TextField(
                  onChanged: (value) => setState(() {
                    _search = value;
                    _page = 1;
                  }),
                  decoration: const InputDecoration(
                    labelText: 'Search shift templates',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                if (_roleError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: MobileSpacing.sm),
                    child: Text(
                      'Operational roles are unavailable. Shifts can still be managed without a role requirement. $_roleError',
                      style: const TextStyle(color: MobilePalette.errorText),
                    ),
                  ),
                const SizedBox(height: MobileSpacing.sm),
                if (_shifts.isEmpty)
                  const _ShiftEmpty(
                    title: 'No shift templates',
                    detail: 'Create a shift template before assigning staff.',
                  )
                else if (_filteredShifts.isEmpty)
                  const _ShiftEmpty(
                    title: 'No matching shifts',
                    detail: 'Try a different label or role name.',
                  )
                else
                  for (final shift in _pageShifts) ...[
                    _shiftCard(shift),
                    const SizedBox(height: MobileSpacing.xs),
                  ],
                if (_filteredShifts.length > _pageSize)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Page $_page of ${(_filteredShifts.length / _pageSize).ceil()}',
                        style: const TextStyle(color: MobilePalette.mutedText),
                      ),
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Previous page',
                            onPressed: _page > 1
                                ? () => setState(() => _page--)
                                : null,
                            icon: const Icon(Icons.chevron_left),
                          ),
                          IconButton(
                            tooltip: 'Next page',
                            onPressed:
                                _page * _pageSize < _filteredShifts.length
                                ? () => setState(() => _page++)
                                : null,
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                    ],
                  ),
              ],
            ),
          ),
  );

  Widget _shiftCard(Map<String, dynamic> shift) {
    final startsAt = DateTime.tryParse(_value(shift, 'startsAt') ?? '');
    final endsAt = DateTime.tryParse(_value(shift, 'endsAt') ?? '');
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.calendar_month_outlined, color: indigo),
        title: Text(
          _value(shift, 'label') ?? 'Shift',
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${startsAt == null ? 'Start unavailable' : _formatDateTime(context, startsAt.toLocal())}'
          ' · ${_value(shift, 'assignedCount') ?? '0'} assigned / '
          '${_value(shift, 'requiredHeadcount') ?? '1'} target',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          _ShiftDetail(
            label: 'Ends',
            value: endsAt == null
                ? 'Unavailable'
                : _formatDateTime(context, endsAt.toLocal()),
          ),
          _ShiftDetail(
            label: 'Required role',
            value: _value(shift, 'requiredOperationalRoleName') ?? 'None',
          ),
          const SizedBox(height: MobileSpacing.xs),
          Wrap(
            spacing: MobileSpacing.xs,
            children: [
              OutlinedButton.icon(
                onPressed: _saving ? null : () => _editShift(shift),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit'),
              ),
              TextButton.icon(
                onPressed: _saving ? null : () => _deleteShift(shift),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ShiftFormValues {
  const _ShiftFormValues({
    required this.label,
    required this.startsAt,
    required this.endsAt,
    required this.headcount,
    required this.requiredRoleId,
  });

  final String label;
  final DateTime startsAt;
  final DateTime endsAt;
  final String headcount;
  final String requiredRoleId;
}

class _ShiftDetail extends StatelessWidget {
  const _ShiftDetail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MobileSummaryRow(
    label: label,
    value: Text(value),
    padding: const EdgeInsets.only(top: MobileSpacing.xs),
  );
}

class _ShiftEmpty extends StatelessWidget {
  const _ShiftEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xxxlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.calendar_month_outlined,
          size: MobileIconSize.feature,
          color: MobilePalette.mutedText,
        ),
        const SizedBox(height: MobileSpacing.buttonVertical),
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

class _ShiftError extends StatelessWidget {
  const _ShiftError({required this.message, required this.onRetry});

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
