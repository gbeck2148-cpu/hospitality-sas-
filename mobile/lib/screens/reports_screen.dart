import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.session, this.venueId});

  final MobileSession session;
  final String? venueId;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  static const _reportOptions = <(String, String, String, bool)>[
    ('sales', 'Sales Summary', 'sales-summary', true),
    ('trend', 'Sales Trend', 'sales-trend', true),
    ('items', 'Sales by Item', 'sales-by-item', true),
    ('labor', 'Labor Cost', 'labor-cost', true),
    ('pnl', 'P&L (Operating)', 'pnl', true),
    ('hourly', 'Hourly Sales', 'sales-hourly', true),
    ('staff', 'Staff Performance', 'staff-performance', true),
    ('kitchen', 'Kitchen Performance', 'kitchen', true),
    ('comparison', 'Period Comparison', 'comparison', true),
    ('customers', 'Customers', 'customers', false),
    ('ltv', 'Customer LTV', 'customer-ltv', false),
    ('stock', 'Low Stock', 'low-stock', true),
    ('valuation', 'Inventory Valuation', 'inventory-valuation', true),
  ];

  late String _from;
  late String _to;
  String _reportKey = 'sales';
  String _reportName = '';
  int? _slaMinutes;
  int? _ltvTop;
  dynamic _report;
  List<Map<String, dynamic>> _savedReports = [];
  String? _exportFormat;
  bool _loading = true;
  bool _saving = false;
  bool _exporting = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _to = _dateOnly(now);
    _from = _dateOnly(now.subtract(const Duration(days: 29)));
    _load();
  }

  (String, String, String, bool) get _selectedOption =>
      _reportOptions.firstWhere((option) => option.$1 == _reportKey);

  Future<void> _load({bool reportOnly = false}) async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final saved = await hospitalityApi.getRows(
        'reports/saved-reports',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (!mounted) return;
      setState(() => _savedReports = saved);
      if (!reportOnly) await _runReport(showLoading: false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _runReport({bool showLoading = true}) async {
    final option = _selectedOption;
    if ((option.$1 == 'kitchen' &&
            (_slaMinutes == null || _slaMinutes! <= 0)) ||
        (option.$1 == 'ltv' && (_ltvTop == null || _ltvTop! <= 0))) {
      setState(
        () => _error = option.$1 == 'kitchen'
            ? 'Enter a positive SLA duration in minutes.'
            : 'Enter a positive number of top customers.',
      );
      return;
    }
    if (option.$4 && widget.venueId == null) {
      setState(() {
        _error = 'Select a venue to load this report.';
        _report = null;
        _loading = false;
      });
      return;
    }
    if (showLoading) {
      setState(() {
        _loading = true;
        _error = null;
        _notice = null;
      });
    }
    try {
      final query = <String, String>{};
      if (option.$4 && widget.venueId != null) {
        query['venueId'] = widget.venueId!;
      }
      if (option.$1 != 'customers' &&
          option.$1 != 'ltv' &&
          option.$1 != 'stock' &&
          option.$1 != 'valuation') {
        query['from'] = _from;
        query['to'] = _to;
      }
      if (option.$1 == 'kitchen') query['slaMinutes'] = '$_slaMinutes';
      if (option.$1 == 'ltv') query['top'] = '$_ltvTop';
      final response = await hospitalityApi.getJson(
        'reports/${option.$3}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: query,
      );
      if (!mounted) return;
      setState(() {
        _report = response;
        _loading = false;
        _notice = 'Report refreshed.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _report = null;
        _loading = false;
      });
    }
  }

  Future<void> _saveReport() async {
    if (_saving || _reportName.trim().isEmpty) return;
    final option = _selectedOption;
    if ((option.$1 == 'kitchen' &&
            (_slaMinutes == null || _slaMinutes! <= 0)) ||
        (option.$1 == 'ltv' && (_ltvTop == null || _ltvTop! <= 0))) {
      setState(
        () => _error = option.$1 == 'kitchen'
            ? 'Enter a positive SLA duration in minutes.'
            : 'Enter a positive number of top customers.',
      );
      return;
    }
    if (option.$4 && widget.venueId == null) {
      setState(
        () => _error = 'Select a venue before saving this property report.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await hospitalityApi.postJson(
        'reports/saved-reports',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'name': _reportName.trim(),
          'reportType': option.$3 == 'sales-summary'
              ? 'SalesSummary'
              : option.$3 == 'sales-trend'
              ? 'SalesTrend'
              : option.$3 == 'sales-by-item'
              ? 'SalesByItem'
              : option.$3 == 'labor-cost'
              ? 'LaborCost'
              : option.$3 == 'pnl'
              ? 'Pnl'
              : option.$3 == 'sales-hourly'
              ? 'SalesHourly'
              : option.$3 == 'staff-performance'
              ? 'StaffPerformance'
              : option.$3 == 'kitchen'
              ? 'Kitchen'
              : option.$3 == 'comparison'
              ? 'Comparison'
              : option.$3 == 'customers'
              ? 'Customers'
              : option.$3 == 'customer-ltv'
              ? 'CustomerLtv'
              : option.$3 == 'low-stock'
              ? 'LowStock'
              : 'InventoryValuation',
          'venueId': option.$4 ? widget.venueId : null,
          'configuration': jsonEncode({
            'from': _from,
            'to': _to,
            'slaMinutes': _slaMinutes,
            'ltvTop': _ltvTop,
          }),
        },
      );
      if (!mounted) return;
      setState(() {
        _reportName = '';
        _notice = 'Saved report created.';
      });
      await _load(reportOnly: true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteSaved(Map<String, dynamic> saved) async {
    final id = _string(saved, 'id');
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete saved report?'),
        content: Text(_string(saved, 'name') ?? 'This saved report'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await hospitalityApi.deleteJson(
        'reports/saved-reports/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      await _load(reportOnly: true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  void _loadSaved(Map<String, dynamic> saved) {
    final type = _string(saved, 'reportType');
    (String, String, String, bool)? option;
    for (final item in _reportOptions) {
      final savedType = switch (item.$3) {
        'sales-summary' => 'SalesSummary',
        'sales-trend' => 'SalesTrend',
        'sales-by-item' => 'SalesByItem',
        'labor-cost' => 'LaborCost',
        'pnl' => 'Pnl',
        'sales-hourly' => 'SalesHourly',
        'staff-performance' => 'StaffPerformance',
        'kitchen' => 'Kitchen',
        'comparison' => 'Comparison',
        'customers' => 'Customers',
        'customer-ltv' => 'CustomerLtv',
        'low-stock' => 'LowStock',
        _ => 'InventoryValuation',
      };
      if (savedType == type) {
        option = item;
        break;
      }
    }
    if (option == null) return;
    final selectedOption = option;
    final configuration = _string(saved, 'configuration');
    if (configuration != null) {
      try {
        final value = jsonDecode(configuration);
        if (value is Map) {
          final from = value['from'];
          final to = value['to'];
          if (from is String) _from = from;
          if (to is String) _to = to;
          if (value['slaMinutes'] is num) {
            _slaMinutes = (value['slaMinutes'] as num).toInt();
          }
          if (value['ltvTop'] is num) {
            _ltvTop = (value['ltvTop'] as num).toInt();
          }
        }
      } catch (_) {}
    }
    setState(() => _reportKey = selectedOption.$1);
    _runReport();
  }

  Future<void> _exportReport() async {
    final option = _selectedOption;
    if (_exporting) return;
    final exportFormat = _exportFormat;
    if (exportFormat == null) {
      setState(() => _error = 'Choose an export format.');
      return;
    }
    if ((option.$1 == 'kitchen' &&
            (_slaMinutes == null || _slaMinutes! <= 0)) ||
        (option.$1 == 'ltv' && (_ltvTop == null || _ltvTop! <= 0))) {
      setState(
        () => _error = option.$1 == 'kitchen'
            ? 'Enter a positive SLA duration in minutes.'
            : 'Enter a positive number of top customers.',
      );
      return;
    }
    if (option.$4 && widget.venueId == null) {
      setState(
        () => _error = 'Select a venue before exporting this property report.',
      );
      return;
    }
    setState(() {
      _exporting = true;
      _error = null;
      _notice = null;
    });
    try {
      final query = <String, String>{'format': exportFormat};
      if (option.$4 && widget.venueId != null) {
        query['venueId'] = widget.venueId!;
      }
      if (option.$1 != 'customers' &&
          option.$1 != 'ltv' &&
          option.$1 != 'stock' &&
          option.$1 != 'valuation') {
        query['from'] = _from;
        query['to'] = _to;
      }
      if (option.$1 == 'kitchen') query['slaMinutes'] = '$_slaMinutes';
      if (option.$1 == 'ltv') query['top'] = '$_ltvTop';
      final bytes = await hospitalityApi.getBytes(
        'reports/${option.$3}/export',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: query,
      );
      final mime = switch (exportFormat) {
        'pdf' => 'application/pdf',
        'xlsx' =>
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        _ => 'text/csv',
      };
      final file = XFile.fromData(
        bytes,
        name: '${option.$3}.$exportFormat',
        mimeType: mime,
      );
      await SharePlus.instance.share(
        ShareParams(files: [file], subject: '${option.$2} export'),
      );
      if (!mounted) return;
      setState(() => _notice = '${option.$2} export is ready.');
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not export report: $error');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _selectDate({required bool from}) async {
    final current = DateTime.tryParse(from ? _from : _to) ?? DateTime.now();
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Reports'),
      actions: [
        IconButton(
          tooltip: 'Refresh report',
          onPressed: _loading ? null : () => _runReport(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: _runReport,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(MobileSpacing.fieldInset),
        children: [
          if (widget.venueId != null)
            Text(
              'Selected property · ${widget.venueId}',
              style: const TextStyle(color: MobilePalette.mutedText),
            )
          else
            const Text(
              'Property reports require a selected venue.',
              style: TextStyle(color: MobilePalette.warningText),
            ),
          const SizedBox(height: MobileSpacing.buttonVertical),
          DropdownButtonFormField<String>(
            initialValue: _reportKey,
            decoration: const InputDecoration(labelText: 'Report'),
            items: [
              for (final option in _reportOptions)
                DropdownMenuItem(value: option.$1, child: Text(option.$2)),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() => _reportKey = value);
              _runReport();
            },
          ),
          const SizedBox(height: MobileSpacing.xs),
          if (_selectedOption.$1 != 'customers' &&
              _selectedOption.$1 != 'ltv' &&
              _selectedOption.$1 != 'stock' &&
              _selectedOption.$1 != 'valuation')
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _loading ? null : () => _selectDate(from: true),
                    child: Text('From · $_from'),
                  ),
                ),
                const SizedBox(width: MobileSpacing.xs),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _loading ? null : () => _selectDate(from: false),
                    child: Text('To · $_to'),
                  ),
                ),
              ],
            ),
          if (_selectedOption.$1 == 'kitchen')
            Padding(
              padding: const EdgeInsets.only(top: MobileSpacing.xs),
              child: TextFormField(
                initialValue: _slaMinutes?.toString() ?? '',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'SLA minutes'),
                onChanged: (value) => _slaMinutes = int.tryParse(value),
              ),
            ),
          if (_selectedOption.$1 == 'ltv')
            Padding(
              padding: const EdgeInsets.only(top: MobileSpacing.xs),
              child: TextFormField(
                initialValue: _ltvTop?.toString() ?? '',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Top customers'),
                onChanged: (value) => _ltvTop = int.tryParse(value),
              ),
            ),
          const SizedBox(height: MobileSpacing.buttonVertical),
          FilledButton.icon(
            onPressed: _loading ? null : _runReport,
            icon: const Icon(Icons.play_arrow_outlined),
            label: const Text('Run report'),
          ),
          const SizedBox(height: MobileSpacing.xs),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _exportFormat,
                  decoration: const InputDecoration(labelText: 'Export format'),
                  items: const [
                    DropdownMenuItem(value: 'csv', child: Text('CSV')),
                    DropdownMenuItem(value: 'xlsx', child: Text('Excel')),
                    DropdownMenuItem(value: 'pdf', child: Text('PDF')),
                  ],
                  onChanged: _exporting
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _exportFormat = value);
                          }
                        },
                ),
              ),
              const SizedBox(width: MobileSpacing.xs),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _loading || _exporting || _exportFormat == null
                      ? null
                      : _exportReport,
                  icon: _exporting
                      ? const SizedBox(
                          width: MobileSpacing.sectionTop,
                          height: MobileSpacing.sectionTop,
                          child: CircularProgressIndicator(
                            strokeWidth: MobileLayout.progressStrokeWidth,
                          ),
                        )
                      : const Icon(Icons.share_outlined),
                  label: Text(_exporting ? 'Preparing…' : 'Export'),
                ),
              ),
            ],
          ),
          if (_error != null) _ReportBanner(message: _error!, error: true),
          if (_notice != null) _ReportBanner(message: _notice!, error: false),
          const SizedBox(height: MobileSpacing.fieldInset),
          TextField(
            key: ValueKey('saved-report-name-$_reportName'),
            decoration: const InputDecoration(labelText: 'Saved report name'),
            onChanged: (value) => _reportName = value,
          ),
          const SizedBox(height: MobileSpacing.xs),
          OutlinedButton.icon(
            onPressed: _saving ? null : _saveReport,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save current report'),
          ),
          const SizedBox(height: MobileSpacing.fieldInset),
          Text(
            'Saved reports',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.xs),
          if (_savedReports.isEmpty)
            const _ReportEmpty(
              title: 'No saved reports',
              detail: 'Save the current report configuration.',
            )
          else
            for (final saved in _savedReports) ...[
              Card(
                child: ListTile(
                  title: Text(_string(saved, 'name') ?? 'Saved report'),
                  subtitle: Text(_string(saved, 'reportType') ?? 'Report'),
                  onTap: () => _loadSaved(saved),
                  trailing: IconButton(
                    tooltip: 'Delete saved report',
                    onPressed: () => _deleteSaved(saved),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
              ),
              const SizedBox(height: MobileSpacing.xs),
            ],
          const SizedBox(height: MobileSpacing.fieldInset),
          Text(
            _selectedOption.$2,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.xs),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: MobileSpacing.xl),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            _buildReportResult(),
        ],
      ),
    ),
  );

  Widget _buildReportResult() {
    if (_report == null) {
      return const _ReportEmpty(
        title: 'No report loaded',
        detail: 'Run the report or select a saved report.',
      );
    }
    if (_report is List) {
      final rows = (_report as List)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      if (rows.isEmpty) {
        return const _ReportEmpty(
          title: 'No report rows',
          detail: 'No records matched this report configuration.',
        );
      }
      return Column(
        children: [
          for (final row in rows) ...[
            Card(child: _ObjectDetails(record: row)),
            const SizedBox(height: MobileSpacing.xs),
          ],
        ],
      );
    }
    if (_report is Map) {
      final record = Map<String, dynamic>.from(_report as Map);
      final nested = record.entries
          .where((entry) => entry.value is List)
          .map((entry) => entry.key)
          .toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(child: _ObjectDetails(record: record, excludeLists: true)),
          for (final key in nested) ...[
            const SizedBox(height: MobileSpacing.buttonVertical),
            Text(key, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: MobileSpacing.xxsPlus),
            _NestedList(value: record[key]),
          ],
        ],
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.fieldInset),
        child: Text('$_report'),
      ),
    );
  }
}

class _ObjectDetails extends StatelessWidget {
  const _ObjectDetails({required this.record, this.excludeLists = false});

  final Map<String, dynamic> record;
  final bool excludeLists;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(MobileSpacing.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in record.entries)
          if ((!excludeLists || entry.value is! List) && entry.value is! Map)
            MobileSummaryRow(
              label: _label(entry.key),
              value: Text(
                entry.value?.toString() ?? '—',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
      ],
    ),
  );
}

class _NestedList extends StatelessWidget {
  const _NestedList({required this.value});

  final dynamic value;

  @override
  Widget build(BuildContext context) {
    if (value is! List) return const SizedBox.shrink();
    final rows = (value as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    if (rows.isEmpty) {
      return const _ReportEmpty(
        title: 'No rows',
        detail: 'This report section has no records.',
      );
    }
    return Column(
      children: [
        for (final row in rows) ...[
          Card(child: _ObjectDetails(record: row)),
          const SizedBox(height: MobileSpacing.xs),
        ],
      ],
    );
  }
}

class _ReportBanner extends StatelessWidget {
  const _ReportBanner({required this.message, required this.error});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: MobileSpacing.buttonVertical),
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

class _ReportEmpty extends StatelessWidget {
  const _ReportEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xl),
    child: Column(
      children: [
        const Icon(Icons.analytics_outlined, color: MobilePalette.mutedText),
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

String? _string(Map<String, dynamic> record, String key) {
  final value = record[key];
  return value?.toString();
}

String _label(String value) => value.replaceAllMapped(
  RegExp(r'([a-z])([A-Z])'),
  (match) => '${match.group(1)} ${match.group(2)}',
);

String _dateOnly(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';
