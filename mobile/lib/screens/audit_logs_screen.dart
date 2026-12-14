import 'dart:convert';

import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

class AuditLogsScreen extends StatefulWidget {
  const AuditLogsScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<AuditLogsScreen> createState() => _AuditLogsScreenState();
}

class _AuditLogsScreenState extends State<AuditLogsScreen> {
  List<Map<String, dynamic>> _entries = [];
  int _page = 1;
  int _totalPages = 0;
  int _totalCount = 0;
  bool _loading = true;
  bool _allowed = true;
  String? _error;
  String _tableName = '';
  String _rowId = '';
  String _actorUserId = '';
  String _from = '';
  String _to = '';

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
      final role = _string(Map<String, dynamic>.from(identity), 'role');
      final jobRoles = identity['jobRoles'];
      final isAuditor =
          jobRoles is List && jobRoles.whereType<String>().contains('Auditor');
      if (role != 'Owner' && role != 'Manager' && !isAuditor) {
        setState(() {
          _allowed = false;
          _loading = false;
        });
        return;
      }

      final query = <String, String>{
        'page': '$_page',
        'pageSize': '25',
        if (_tableName.trim().isNotEmpty) 'tableName': _tableName.trim(),
        if (_rowId.trim().isNotEmpty) 'rowId': _rowId.trim(),
        if (_actorUserId.trim().isNotEmpty) 'actorUserId': _actorUserId.trim(),
        if (_from.isNotEmpty) 'from': _isoDateTime(_from),
        if (_to.isNotEmpty) 'to': _isoDateTime(_to),
      };
      final response = await hospitalityApi.getJson(
        'audit-logs',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: query,
      );
      if (response is! Map) {
        throw const FormatException('The audit log response is invalid.');
      }
      final payload = Map<String, dynamic>.from(response);
      final rawItems = payload['items'];
      if (rawItems is! List) {
        throw const FormatException(
          'The audit log response did not contain items.',
        );
      }
      if (!mounted) return;
      setState(() {
        _allowed = true;
        _entries = rawItems
            .whereType<Map>()
            .map((entry) => Map<String, dynamic>.from(entry))
            .toList();
        _page = _integer(payload, 'page') ?? _page;
        _totalPages = _integer(payload, 'totalPages') ?? 0;
        _totalCount = _integer(payload, 'totalCount') ?? _entries.length;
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

  Future<void> _selectDate(bool from) async {
    final value = from ? _from : _to;
    final current = DateTime.tryParse(value) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: MobileDateBounds.earliest(),
      lastDate: MobileDateBounds.latest(),
    );
    if (selected == null) return;
    setState(() {
      if (from) {
        _from = _dateOnly(selected);
      } else {
        _to = _dateOnly(selected);
      }
    });
  }

  void _applyFilters() {
    setState(() => _page = 1);
    _load();
  }

  void _clearFilters() {
    setState(() {
      _tableName = '';
      _rowId = '';
      _actorUserId = '';
      _from = '';
      _to = '';
      _page = 1;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Audit log'),
      actions: [
        IconButton(
          tooltip: 'Refresh audit log',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : !_allowed
        ? const _AuditEmpty(
            title: 'Access restricted',
            detail:
                'Audit logs are available to owners, managers, and auditors.',
          )
        : _error != null
        ? _AuditError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              children: [
                Text(
                  'Audit log',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: enamel,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: MobileSpacing.xxs),
                const Text(
                  'Review tenant-scoped record changes and before/after values.',
                  style: TextStyle(color: MobilePalette.mutedText),
                ),
                const SizedBox(height: MobileSpacing.sm),
                TextFormField(
                  key: ValueKey('audit-table-$_tableName'),
                  initialValue: _tableName,
                  decoration: const InputDecoration(
                    labelText: 'Table',
                    hintText: 'e.g. hotel_reservations',
                  ),
                  onChanged: (value) => _tableName = value,
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextFormField(
                  key: ValueKey('audit-row-$_rowId'),
                  initialValue: _rowId,
                  decoration: const InputDecoration(labelText: 'Record ID'),
                  onChanged: (value) => _rowId = value,
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextFormField(
                  key: ValueKey('audit-actor-$_actorUserId'),
                  initialValue: _actorUserId,
                  decoration: const InputDecoration(labelText: 'Actor user ID'),
                  onChanged: (value) => _actorUserId = value,
                ),
                const SizedBox(height: MobileSpacing.xs),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _selectDate(true),
                        child: Text(_from.isEmpty ? 'From' : 'From · $_from'),
                      ),
                    ),
                    const SizedBox(width: MobileSpacing.xs),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _selectDate(false),
                        child: Text(_to.isEmpty ? 'To exclusive' : 'To · $_to'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: MobileSpacing.buttonVertical),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _applyFilters,
                        icon: const Icon(Icons.search),
                        label: const Text('Apply filters'),
                      ),
                    ),
                    const SizedBox(width: MobileSpacing.xs),
                    OutlinedButton(
                      onPressed: _clearFilters,
                      child: const Text('Clear'),
                    ),
                  ],
                ),
                const SizedBox(height: MobileSpacing.fieldInset),
                if (_entries.isEmpty)
                  const _AuditEmpty(
                    title: 'No audit records',
                    detail: 'No changes match the selected filters.',
                  )
                else
                  for (final entry in _entries) ...[
                    _auditCard(entry),
                    const SizedBox(height: MobileSpacing.xs),
                  ],
                if (_totalPages > 1)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '$_totalCount records · Page $_page of $_totalPages',
                      ),
                      Row(
                        children: [
                          OutlinedButton(
                            onPressed: _loading || _page <= 1
                                ? null
                                : () {
                                    setState(() => _page--);
                                    _load();
                                  },
                            child: const Text('Previous'),
                          ),
                          const SizedBox(width: MobileSpacing.xs),
                          OutlinedButton(
                            onPressed: _loading || _page >= _totalPages
                                ? null
                                : () {
                                    setState(() => _page++);
                                    _load();
                                  },
                            child: const Text('Next'),
                          ),
                        ],
                      ),
                    ],
                  ),
              ],
            ),
          ),
  );

  Widget _auditCard(Map<String, dynamic> entry) {
    final operation = _string(entry, 'operation') ?? 'Unknown';
    final tableName = _string(entry, 'tableName') ?? 'Unknown table';
    final rowId = _string(entry, 'rowId');
    final actorId = _string(entry, 'actorUserId');
    final actorIp = _string(entry, 'actorIp');
    final occurredAt = _string(entry, 'occurredAt');
    final correlationId = _string(entry, 'correlationId');
    final requestId = _string(entry, 'requestId');
    Color operationColor;
    if (operation == 'DELETE') {
      operationColor = MobilePalette.errorText;
    } else if (operation == 'INSERT') {
      operationColor = MobilePalette.successText;
    } else {
      operationColor = indigo;
    }
    return Card(
      child: ExpansionTile(
        leading: Icon(
          operation == 'DELETE'
              ? Icons.remove_circle_outline
              : operation == 'INSERT'
              ? Icons.add_circle_outline
              : Icons.edit_outlined,
          color: operationColor,
        ),
        title: Text(
          tableName,
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text('$operation · ${occurredAt ?? 'Time unavailable'}'),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          _AuditSummary(label: 'Record', value: rowId ?? '—'),
          _AuditSummary(label: 'Actor', value: actorId ?? 'System'),
          _AuditSummary(label: 'IP', value: actorIp ?? '—'),
          _AuditSummary(label: 'Correlation', value: correlationId ?? '—'),
          _AuditSummary(label: 'Request', value: requestId ?? '—'),
          const SizedBox(height: MobileSpacing.xs),
          const Text(
            'Before',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          _PrettyJson(value: entry['oldData']),
          const SizedBox(height: MobileSpacing.xs),
          const Text(
            'After',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          _PrettyJson(value: entry['newData']),
        ],
      ),
    );
  }
}

class _PrettyJson extends StatelessWidget {
  const _PrettyJson({required this.value});

  final dynamic value;

  @override
  Widget build(BuildContext context) {
    var text = '—';
    if (value is String && (value as String).isNotEmpty) {
      try {
        text = const JsonEncoder.withIndent(
          '  ',
        ).convert(jsonDecode(value as String));
      } catch (_) {
        text = value as String;
      }
    } else if (value != null) {
      text = const JsonEncoder.withIndent('  ').convert(value);
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: MobileSpacing.xxs),
      padding: const EdgeInsets.all(MobileSpacing.buttonVertical),
      decoration: BoxDecoration(
        color: MobilePalette.neutralSurfaceBright,
        borderRadius: BorderRadius.circular(MobileRadius.tooltip),
        border: Border.all(color: MobilePalette.neutralBorder),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: MobileTypography.bodySmall,
          color: MobilePalette.strongText,
        ),
      ),
    );
  }
}

class _AuditSummary extends StatelessWidget {
  const _AuditSummary({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MobileSummaryRow(
    label: label,
    value: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
  );
}

class _AuditEmpty extends StatelessWidget {
  const _AuditEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.history,
          size: MobileIconSize.emptyState,
          color: MobilePalette.mutedText,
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

class _AuditError extends StatelessWidget {
  const _AuditError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: MobilePalette.errorText),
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

int? _integer(Map<String, dynamic> record, String key) {
  final value = record[key];
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value');
}

String _dateOnly(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

String _isoDateTime(String date) =>
    DateTime.parse('${date}T00:00:00').toUtc().toIso8601String();
