import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/payroll_run_payload.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

class PayrollScreen extends StatefulWidget {
  const PayrollScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<PayrollScreen> createState() => _PayrollScreenState();
}

class _PayrollScreenState extends State<PayrollScreen> {
  List<Map<String, dynamic>> _runs = [];
  List<String> _currencies = [];
  final _threshold = TextEditingController();
  final _multiplier = TextEditingController();
  final _minimumRest = TextEditingController();
  String _search = '';
  String _statusFilter = 'All';
  String _section = 'runs';
  int _weekStartDay = 0;
  bool _includeTips = false;
  bool _isOwner = false;
  bool _isManager = false;
  bool _loading = true;
  bool _savingRules = false;
  bool _creatingRun = false;
  String? _error;
  String? _rulesError;
  String? _currencyError;

  List<Map<String, dynamic>> get _visibleRuns {
    final query = _search.trim().toLowerCase();
    return _runs.where((run) {
      final status = _string(run, 'status') ?? '';
      if (_statusFilter != 'All' && status != _statusFilter) return false;
      if (query.isEmpty) return true;
      return [
        _string(run, 'periodStart'),
        _string(run, 'periodEnd'),
        _string(run, 'status'),
        _string(run, 'currencyCode'),
      ].whereType<String>().any((value) => value.toLowerCase().contains(query));
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _threshold.dispose();
    _multiplier.dispose();
    _minimumRest.dispose();
    super.dispose();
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
      final isOwner = role == 'Owner';
      final isManager = role == 'Manager';
      final requests = <Future<dynamic>>[
        hospitalityApi.getRows(
          'payroll/runs',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getJson(
          'payroll/run-currencies',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ];
      if (isOwner || isManager) {
        requests.add(
          hospitalityApi.getJson(
            'payroll/overtime-rules',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
          ),
        );
      }
      final values = await Future.wait(requests);
      if (!mounted) return;
      final currencyResponse = values[1];
      final currencies = currencyResponse is List
          ? currencyResponse.whereType<String>().toList()
          : <String>[];
      setState(() {
        _runs = values[0] as List<Map<String, dynamic>>;
        _currencies = currencies;
        _isOwner = isOwner;
        _isManager = isManager;
        _currencyError = currencyResponse is List
            ? null
            : 'The payroll currency endpoint returned invalid data.';
        if (isOwner || isManager) {
          final rawRules = values[2];
          if (rawRules is Map) {
            final rules = Map<String, dynamic>.from(rawRules);
            _threshold.text = _string(rules, 'overtimeThresholdHours') ?? '';
            _multiplier.text = _string(rules, 'overtimeMultiplier') ?? '';
            _minimumRest.text = _string(rules, 'minimumRestHours') ?? '';
            _weekStartDay = _number(rules, 'weekStartDay')?.toInt() ?? 0;
            _includeTips = rules['includeTipsInPayroll'] == true;
            _rulesError = null;
          } else {
            _rulesError = 'The overtime-rules endpoint returned invalid data.';
          }
        } else {
          _rulesError = null;
        }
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

  Future<void> _createRun() async {
    if (_creatingRun || _currencies.isEmpty) return;
    DateTime? start;
    DateTime? end;
    var currency = _currencies.length == 1 ? _currencies.first : '';
    final values = await showDialog<_PayrollRunForm>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('New payroll run'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final selected = await _pickDate(context, start);
                  if (selected != null) {
                    setDialogState(() => start = selected);
                  }
                },
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(
                  'Period start · ${start == null ? 'Select date' : _dateOnly(start!)}',
                ),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final selected = await _pickDate(context, end ?? start);
                  if (selected != null) setDialogState(() => end = selected);
                },
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  'Period end · ${end == null ? 'Select date' : _dateOnly(end!)}',
                ),
              ),
              const SizedBox(height: MobileSpacing.xs),
              DropdownButtonFormField<String>(
                initialValue: currency.isEmpty ? null : currency,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Payroll currency',
                ),
                items: [
                  for (final code in _currencies)
                    DropdownMenuItem(value: code, child: Text(code)),
                ],
                onChanged: (value) =>
                    setDialogState(() => currency = value ?? ''),
              ),
              const SizedBox(height: MobileSpacing.xxsPlus),
              const Text(
                'Use separate runs for different currencies. FX uses approved rates effective on the period end.',
                style: TextStyle(
                  color: MobilePalette.mutedText,
                  fontSize: MobileTypography.bodySmall,
                ),
              ),
              if (_currencyError != null)
                Padding(
                  padding: const EdgeInsets.only(top: MobileSpacing.xxsPlus),
                  child: Text(
                    _currencyError!,
                    style: const TextStyle(color: MobilePalette.errorText),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed:
                  start == null ||
                      end == null ||
                      end!.isBefore(start!) ||
                      currency.isEmpty
                  ? null
                  : () => Navigator.pop(
                      context,
                      _PayrollRunForm(
                        periodStart: start!,
                        periodEnd: end!,
                        currencyCode: currency,
                      ),
                    ),
              child: const Text('Create run'),
            ),
          ],
        ),
      ),
    );
    if (values == null || !mounted) return;
    try {
      final payload = createPayrollRunPayload(
        periodStart: values.periodStart,
        periodEnd: values.periodEnd,
        currencyCode: values.currencyCode,
      );
      setState(() => _creatingRun = true);
      await hospitalityApi.postJson(
        'payroll/runs',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: payload,
      );
      if (!mounted) return;
      _showMessage('Payroll run created.');
      await _load();
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _creatingRun = false);
    }
  }

  Future<DateTime?> _pickDate(BuildContext context, DateTime? initial) =>
      showDatePicker(
        context: context,
        initialDate: initial ?? DateTime.now(),
        firstDate: MobileDateBounds.earliest(),
        lastDate: MobileDateBounds.latest(),
      );

  Future<void> _saveRules() async {
    if (!_isOwner || _savingRules) return;
    final threshold = double.tryParse(_threshold.text.trim());
    final multiplier = double.tryParse(_multiplier.text.trim());
    final rest = double.tryParse(_minimumRest.text.trim());
    if (threshold == null ||
        threshold <= 0 ||
        multiplier == null ||
        multiplier < 1 ||
        rest == null ||
        rest <= 0 ||
        rest > 24 ||
        _weekStartDay < 0 ||
        _weekStartDay > 6) {
      _showMessage(
        'Enter a positive overtime threshold, multiplier of at least 1, rest time up to 24 hours, and valid week start.',
      );
      return;
    }
    setState(() => _savingRules = true);
    try {
      await hospitalityApi.putJson(
        'payroll/overtime-rules',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'overtimeThresholdHours': threshold,
          'overtimeMultiplier': multiplier,
          'includeTipsInPayroll': _includeTips,
          'weekStartDay': _weekStartDay,
          'minimumRestHours': rest,
        },
      );
      if (!mounted) return;
      _showMessage('Payroll calculation rules saved.');
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _savingRules = false);
    }
  }

  Future<bool> _confirm(String title, String detail, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _voidRun(Map<String, dynamic> run) async {
    final id = _string(run, 'id');
    if (id == null || _string(run, 'status') != 'Draft') return;
    if (!await _confirm(
      'Void payroll run?',
      'This marks the draft payroll run as voided.',
      'Void run',
    )) {
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'payroll/runs/$id/void',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      'Payroll run voided.',
    );
  }

  Future<void> _deleteRun(Map<String, dynamic> run) async {
    final id = _string(run, 'id');
    if (id == null ||
        _string(run, 'status') != 'Draft' ||
        run['journalEntryId'] != null) {
      return;
    }
    if (!await _confirm(
      'Delete draft payroll run?',
      'This cannot be undone. Delete the draft run for ${_string(run, 'periodStart')} to ${_string(run, 'periodEnd')}?',
      'Delete run',
    )) {
      return;
    }
    await _runAction(
      () => hospitalityApi.deleteJson(
        'payroll/runs/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      ),
      'Draft payroll run deleted.',
    );
  }

  Future<void> _runAction(
    Future<dynamic> Function() action,
    String successMessage,
  ) async {
    try {
      await action();
      if (!mounted) return;
      _showMessage(successMessage);
      await _load();
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    }
  }

  Future<void> _showDetails(Map<String, dynamic> run) async {
    final id = _string(run, 'id');
    if (id == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _PayrollRunDetailSheet(session: widget.session, runId: id),
    );
  }

  String _money(dynamic raw, String? currency) {
    final amount = raw is num ? raw.toDouble() : double.tryParse('$raw');
    if (amount == null) return 'Unavailable';
    return '${currency ?? 'Currency not set'} ${amount.toStringAsFixed(2)}';
  }

  String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Payroll'),
      actions: [
        IconButton(
          tooltip: 'Refresh payroll',
          onPressed: _loading || _creatingRun || _savingRules ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: _section == 'runs'
        ? FloatingActionButton.extended(
            onPressed:
                _loading ||
                    _creatingRun ||
                    _currencies.isEmpty ||
                    _currencyError != null
                ? null
                : _createRun,
            icon: _creatingRun
                ? const SizedBox(
                    width: MobileSpacing.sectionTop,
                    height: MobileSpacing.sectionTop,
                    child: CircularProgressIndicator(
                      strokeWidth: MobileLayout.progressStrokeWidth,
                    ),
                  )
                : const Icon(Icons.add),
            label: Text(_creatingRun ? 'Creating…' : 'New payroll run'),
          )
        : null,
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _PayrollError(message: _error!, onRetry: _load)
        : Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MobileSpacing.fieldInset,
                  MobileSpacing.xs,
                  MobileSpacing.fieldInset,
                  MobileSpacing.xxs,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'runs',
                        label: Text('Payroll runs'),
                        icon: Icon(Icons.receipt_long_outlined),
                      ),
                      ButtonSegment(
                        value: 'rules',
                        label: Text('Calculation rules'),
                        icon: Icon(Icons.tune_outlined),
                      ),
                    ],
                    selected: {_section},
                    onSelectionChanged: (selection) =>
                        setState(() => _section = selection.first),
                  ),
                ),
              ),
              Expanded(
                child: _section == 'runs' ? _buildRuns() : _buildRules(),
              ),
            ],
          ),
  );

  Widget _buildRuns() => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      children: [
        Text(
          'Payroll runs',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: enamel,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: MobileSpacing.dense),
        const Text(
          'Review calculated compensation for each pay period and currency.',
          style: TextStyle(color: MobilePalette.mutedText),
        ),
        if (_currencyError != null)
          Padding(
            padding: const EdgeInsets.only(top: MobileSpacing.buttonVertical),
            child: Text(
              _currencyError!,
              style: const TextStyle(color: MobilePalette.errorText),
            ),
          )
        else if (_currencies.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: MobileSpacing.buttonVertical),
            child: Text(
              'No approved payroll currencies are available. Approve a payroll jurisdiction before creating a run.',
              style: TextStyle(color: MobilePalette.warningText),
            ),
          ),
        const SizedBox(height: MobileSpacing.sm),
        TextField(
          onChanged: (value) => setState(() => _search = value),
          decoration: const InputDecoration(
            labelText: 'Search payroll runs',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: MobileSpacing.xs),
        DropdownButtonFormField<String>(
          initialValue: _statusFilter,
          decoration: const InputDecoration(labelText: 'Status'),
          items: const [
            DropdownMenuItem(value: 'All', child: Text('All statuses')),
            DropdownMenuItem(value: 'Draft', child: Text('Draft')),
            DropdownMenuItem(value: 'Finalized', child: Text('Finalized')),
            DropdownMenuItem(value: 'Paid', child: Text('Paid')),
            DropdownMenuItem(value: 'Voided', child: Text('Voided')),
          ],
          onChanged: (value) => setState(() => _statusFilter = value ?? 'All'),
        ),
        const SizedBox(height: MobileSpacing.fieldInset),
        if (_runs.isEmpty)
          const _PayrollEmpty(
            title: 'No payroll runs',
            detail: 'Create a payroll run to calculate employee compensation.',
          )
        else if (_visibleRuns.isEmpty)
          const _PayrollEmpty(
            title: 'No matching runs',
            detail: 'Change the search or status filter.',
          )
        else
          for (final run in _visibleRuns) ...[
            _runCard(run),
            const SizedBox(height: MobileSpacing.xs),
          ],
      ],
    ),
  );

  Widget _runCard(Map<String, dynamic> run) {
    final status = _string(run, 'status') ?? 'Unknown';
    final currency = _string(run, 'currencyCode');
    final hasJournal = run['journalEntryId'] != null;
    return Card(
      child: ExpansionTile(
        leading: Icon(
          Icons.receipt_long_outlined,
          color: status == 'Paid' ? teal : indigo,
        ),
        title: Text(
          '${_string(run, 'periodStart') ?? 'Start unavailable'} — '
          '${_string(run, 'periodEnd') ?? 'End unavailable'}',
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '$status · ${_string(run, 'currencyCode') ?? 'Currency unavailable'}'
          ' · Net ${_money(run['totalNet'], currency)}',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          _PayrollDetailLine(
            label: 'Gross',
            value: _money(run['totalGross'], currency),
          ),
          _PayrollDetailLine(
            label: 'Tax',
            value: _money(run['totalTax'], currency),
          ),
          _PayrollDetailLine(
            label: 'Base currency',
            value: _string(run, 'baseCurrencyCode') ?? 'Not available',
          ),
          if (run['accrualFxRate'] is num)
            _PayrollDetailLine(
              label: 'Accrual FX',
              value:
                  '1 ${currency ?? ''} = ${run['accrualFxRate']} ${_string(run, 'baseCurrencyCode') ?? ''}',
            ),
          if (run['paymentDate'] != null)
            _PayrollDetailLine(
              label: 'Payment date',
              value: _string(run, 'paymentDate')!,
            ),
          if (run['journalEntryId'] != null)
            const _PayrollDetailLine(label: 'Accrual journal', value: 'Posted'),
          if (run['paymentJournalEntryId'] != null)
            const _PayrollDetailLine(label: 'Payment journal', value: 'Posted'),
          const SizedBox(height: MobileSpacing.xs),
          Wrap(
            spacing: MobileSpacing.xs,
            runSpacing: MobileSpacing.xxsPlus,
            children: [
              OutlinedButton(
                onPressed: () => _showDetails(run),
                child: const Text('View details'),
              ),
              if (status == 'Draft')
                OutlinedButton(
                  onPressed: () => _voidRun(run),
                  child: const Text('Void'),
                ),
              if (status == 'Draft' && !hasJournal)
                TextButton(
                  onPressed: () => _deleteRun(run),
                  child: const Text('Delete draft'),
                ),
              if (status == 'Draft')
                const Text(
                  'Finalization requires an approved PayrollApproval proposal. Manage and approve it in Automations.',
                  style: TextStyle(color: MobilePalette.warningText),
                ),
              if (status == 'Finalized')
                const Text(
                  'Salary payout requires an approved PayrollPayout proposal. Manage and approve it in Automations.',
                  style: TextStyle(color: MobilePalette.mutedText),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRules() => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      children: [
        Text(
          'Payroll calculation rules',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: enamel,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: MobileSpacing.dense),
        const Text(
          'The tenant timezone controls pay-period boundaries. Week start is used for weekly overtime.',
          style: TextStyle(color: MobilePalette.mutedText),
        ),
        if (!_isOwner && !_isManager)
          const Padding(
            padding: EdgeInsets.only(top: MobileSpacing.md),
            child: _PayrollEmpty(
              title: 'Rules are restricted',
              detail: 'Only tenant owners and managers can view payroll rules.',
            ),
          )
        else if (_rulesError != null)
          Padding(
            padding: const EdgeInsets.only(top: MobileSpacing.md),
            child: _PayrollError(message: _rulesError!, onRetry: _load),
          )
        else ...[
          const SizedBox(height: MobileSpacing.sectionTop),
          TextField(
            controller: _threshold,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            readOnly: !_isOwner,
            decoration: const InputDecoration(
              labelText: 'Overtime threshold (hours)',
            ),
          ),
          const SizedBox(height: MobileSpacing.sm),
          TextField(
            controller: _multiplier,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            readOnly: !_isOwner,
            decoration: const InputDecoration(labelText: 'Overtime multiplier'),
          ),
          const SizedBox(height: MobileSpacing.sm),
          DropdownButtonFormField<int>(
            initialValue: _weekStartDay,
            decoration: const InputDecoration(labelText: 'Week starts'),
            items: const [
              DropdownMenuItem(value: 0, child: Text('Sunday')),
              DropdownMenuItem(value: 1, child: Text('Monday')),
              DropdownMenuItem(value: 2, child: Text('Tuesday')),
              DropdownMenuItem(value: 3, child: Text('Wednesday')),
              DropdownMenuItem(value: 4, child: Text('Thursday')),
              DropdownMenuItem(value: 5, child: Text('Friday')),
              DropdownMenuItem(value: 6, child: Text('Saturday')),
            ],
            onChanged: _isOwner
                ? (value) => setState(() => _weekStartDay = value ?? 0)
                : null,
          ),
          const SizedBox(height: MobileSpacing.sm),
          TextField(
            controller: _minimumRest,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            readOnly: !_isOwner,
            decoration: const InputDecoration(
              labelText: 'Minimum rest between shifts (hours)',
              helperText: 'Must be greater than 0 and no more than 24.',
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Include allocated tips'),
            value: _includeTips,
            onChanged: _isOwner
                ? (value) => setState(() => _includeTips = value)
                : null,
          ),
          if (_isOwner) ...[
            const SizedBox(height: MobileSpacing.xs),
            FilledButton.icon(
              onPressed: _savingRules ? null : _saveRules,
              icon: _savingRules
                  ? const SizedBox(
                      width: MobileSpacing.sectionTop,
                      height: MobileSpacing.sectionTop,
                      child: CircularProgressIndicator(
                        strokeWidth: MobileLayout.progressStrokeWidth,
                      ),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(_savingRules ? 'Saving…' : 'Save calculation rules'),
            ),
          ],
        ],
      ],
    ),
  );
}

class _PayrollRunForm {
  const _PayrollRunForm({
    required this.periodStart,
    required this.periodEnd,
    required this.currencyCode,
  });

  final DateTime periodStart;
  final DateTime periodEnd;
  final String currencyCode;
}

class _PayrollRunDetailSheet extends StatefulWidget {
  const _PayrollRunDetailSheet({required this.session, required this.runId});

  final MobileSession session;
  final String runId;

  @override
  State<_PayrollRunDetailSheet> createState() => _PayrollRunDetailSheetState();
}

class _PayrollRunDetailSheetState extends State<_PayrollRunDetailSheet> {
  late final Future<List<dynamic>> _detail;
  String? _downloadingPayslipId;

  @override
  void initState() {
    super.initState();
    _detail = Future.wait<dynamic>([
      hospitalityApi.getJson(
        'payroll/runs/${widget.runId}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      ),
      hospitalityApi.getRows(
        'payroll/runs/${widget.runId}/payslips',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      ),
    ]);
  }

  Future<void> _downloadPayslip(Map<String, dynamic> payslip) async {
    final id = _string(payslip, 'id');
    if (id == null || _downloadingPayslipId != null) return;
    setState(() => _downloadingPayslipId = id);
    try {
      final bytes = await hospitalityApi.getBytes(
        'payroll/payslips/$id/pdf',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      final staffName = (_string(payslip, 'staffName') ?? 'payslip')
          .trim()
          .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-+|-+$'), '');
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              name: 'payslip-${staffName.isEmpty ? id : staffName}.pdf',
              mimeType: 'application/pdf',
            ),
          ],
          subject: 'Payslip PDF',
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not share payslip: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _downloadingPayslipId = null);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        MobileSpacing.sectionTop,
        MobileSpacing.xs,
        MobileSpacing.sectionTop,
        MobileSpacing.lg,
      ),
      child: FutureBuilder<List<dynamic>>(
        future: _detail,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SizedBox(
              height: MobileLayout.detailPlaceholderHeight,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snapshot.hasError) {
            return SizedBox(
              height: MobileLayout.detailPlaceholderHeight,
              child: Center(
                child: Text(
                  'Could not load payroll run details: ${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final rawRun = snapshot.data![0];
          if (rawRun is! Map) {
            return const SizedBox(
              height: MobileLayout.detailPlaceholderHeight,
              child: Center(child: Text('Payroll run details are invalid.')),
            );
          }
          final run = Map<String, dynamic>.from(rawRun);
          final rawPayslips = snapshot.data![1];
          final payslips = rawPayslips is List<Map<String, dynamic>>
              ? rawPayslips
              : <Map<String, dynamic>>[];
          final currency = _string(run, 'currencyCode');
          final lines = run['lines'] is List
              ? (run['lines'] as List).whereType<Map>().toList()
              : <Map>[];
          return SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.82,
            child: ListView(
              children: [
                Text(
                  'Payroll run detail',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: enamel,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: MobileSpacing.sm),
                _PayrollDetailLine(
                  label: 'Period',
                  value:
                      '${_string(run, 'periodStart') ?? ''} — ${_string(run, 'periodEnd') ?? ''}',
                ),
                _PayrollDetailLine(
                  label: 'Status',
                  value: _string(run, 'status') ?? 'Unknown',
                ),
                _PayrollDetailLine(
                  label: 'Gross',
                  value: _money(run['totalGross'], currency),
                ),
                _PayrollDetailLine(
                  label: 'Employee tax',
                  value: _money(run['totalTax'], currency),
                ),
                _PayrollDetailLine(
                  label: 'Net pay',
                  value: _money(run['totalNet'], currency),
                ),
                if (run['accrualFxRate'] is num)
                  _PayrollDetailLine(
                    label: 'Accrual FX',
                    value:
                        '1 ${currency ?? ''} = ${run['accrualFxRate']} ${_string(run, 'baseCurrencyCode') ?? ''}',
                  ),
                if (run['paymentFxRate'] is num)
                  _PayrollDetailLine(
                    label: 'Payment FX',
                    value:
                        '1 ${currency ?? ''} = ${run['paymentFxRate']} ${_string(run, 'baseCurrencyCode') ?? ''}',
                  ),
                if (run['paymentFxDifferenceBaseAmount'] is num)
                  _PayrollDetailLine(
                    label: 'Realized FX',
                    value: _money(
                      run['paymentFxDifferenceBaseAmount'],
                      _string(run, 'baseCurrencyCode'),
                    ),
                  ),
                if (_string(run, 'status') == 'Draft')
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: MobileSpacing.buttonVertical,
                    ),
                    child: Text(
                      run['journalEntryId'] != null
                          ? 'An accrual journal has posted. Finalization requires an approved PayrollApproval proposal; manage it in Automations.'
                          : 'Finalization requires an approved PayrollApproval proposal; manage it in Automations.',
                      style: TextStyle(color: MobilePalette.warningText),
                    ),
                  ),
                if (lines.isNotEmpty) ...[
                  const SizedBox(height: MobileSpacing.md),
                  Text(
                    'Line items (${lines.length})',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: MobileSpacing.xs),
                  for (final line in lines)
                    _PayrollLineItem(
                      line: Map<String, dynamic>.from(line),
                      currency: currency,
                    ),
                ],
                if ((_string(run, 'status') ?? '') != 'Draft') ...[
                  const SizedBox(height: MobileSpacing.md),
                  Text(
                    'Issued payslips (${payslips.length})',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  for (final slip in payslips) ...[
                    _PayrollDetailLine(
                      label: _string(slip, 'staffName') ?? 'Payslip',
                      value: _money(
                        slip['netPay'],
                        _string(slip, 'currencyCode'),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: _downloadingPayslipId != null
                            ? null
                            : () => _downloadPayslip(slip),
                        icon: _downloadingPayslipId == _string(slip, 'id')
                            ? const SizedBox(
                                width: MobileLayout.inlineProgressIndicatorSize,
                                height:
                                    MobileLayout.inlineProgressIndicatorSize,
                                child: CircularProgressIndicator(
                                  strokeWidth: MobileLayout.progressStrokeWidth,
                                ),
                              )
                            : const Icon(Icons.picture_as_pdf_outlined),
                        label: Text(
                          _downloadingPayslipId == _string(slip, 'id')
                              ? 'Preparing PDF…'
                              : 'Share PDF',
                        ),
                      ),
                    ),
                    const SizedBox(height: MobileSpacing.xs),
                  ],
                ],
                if (run['journalEntryId'] != null)
                  const _PayrollDetailLine(
                    label: 'Accrual journal',
                    value: 'Posted',
                  ),
                if (run['paymentJournalEntryId'] != null)
                  const _PayrollDetailLine(
                    label: 'Payment journal',
                    value: 'Posted',
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class _PayrollLineItem extends StatelessWidget {
  const _PayrollLineItem({required this.line, required this.currency});

  final Map<String, dynamic> line;
  final String? currency;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _string(line, 'staffMemberName') ?? 'Staff profile unavailable',
            style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.xxs),
          Text(
            '${_string(line, 'payType') ?? 'Pay type unavailable'} · '
            'Regular ${_string(line, 'regularHours') ?? '0'}h · '
            'Overtime ${_string(line, 'overtimeHours') ?? '0'}h',
            style: const TextStyle(color: MobilePalette.mutedText),
          ),
          const SizedBox(height: MobileSpacing.xs),
          _PayrollDetailLine(
            label: 'Gross',
            value: _money(line['grossPay'], currency),
          ),
          _PayrollDetailLine(
            label: 'Tax',
            value: _money(line['employeeTaxes'], currency),
          ),
          _PayrollDetailLine(
            label: 'Deductions',
            value: _money(line['employeeDeductions'], currency),
          ),
          _PayrollDetailLine(
            label: 'Net',
            value: _money(line['netPay'], currency),
          ),
          if (line['openEntryCount'] is num &&
              (line['openEntryCount'] as num) > 0)
            Text(
              'Open time entries: ${line['openEntryCount']}',
              style: const TextStyle(color: MobilePalette.warningText),
            ),
          if (line['unapprovedEntryCount'] is num &&
              (line['unapprovedEntryCount'] as num) > 0)
            Text(
              'Unapproved time entries: ${line['unapprovedEntryCount']}',
              style: const TextStyle(color: MobilePalette.warningText),
            ),
        ],
      ),
    ),
  );
}

class _PayrollDetailLine extends StatelessWidget {
  const _PayrollDetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MobileSummaryRow(
    label: label,
    value: Text(value),
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.dense),
  );
}

class _PayrollEmpty extends StatelessWidget {
  const _PayrollEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xxlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.receipt_long_outlined,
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

class _PayrollError extends StatelessWidget {
  const _PayrollError({required this.message, required this.onRetry});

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
  if (value == null) return null;
  return value.toString();
}

num? _number(Map<String, dynamic> record, String key) {
  final value = record[key];
  if (value is num) return value;
  return num.tryParse('$value');
}

String _money(dynamic raw, String? currency) {
  final amount = raw is num ? raw.toDouble() : double.tryParse('$raw');
  if (amount == null) return 'Unavailable';
  return '${currency ?? 'Currency not set'} ${amount.toStringAsFixed(2)}';
}
