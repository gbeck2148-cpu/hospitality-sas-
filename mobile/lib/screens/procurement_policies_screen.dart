import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/procurement_policy.dart';
import '../data/procurement_requisition.dart';
import '../ui/mobile_theme.dart';

class ProcurementPoliciesScreen extends StatefulWidget {
  const ProcurementPoliciesScreen({
    super.key,
    required this.session,
    required this.venueId,
  });

  final MobileSession session;
  final String? venueId;

  @override
  State<ProcurementPoliciesScreen> createState() =>
      _ProcurementPoliciesScreenState();
}

class _ProcurementPoliciesScreenState extends State<ProcurementPoliciesScreen> {
  List<ProcurementApprovalRule> _rules = [];
  List<ProcurementDelegation> _delegations = [];
  List<ProcurementTenantUser> _users = [];
  List<ProcurementCurrency> _currencies = [];
  String _section = 'Approval rules';
  bool _isOwner = false;
  bool _isManager = false;
  bool _loading = true;
  String? _error;
  String? _busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool showLoading = true}) async {
    if (!mounted) return;
    setState(() {
      if (showLoading) _loading = true;
      _error = null;
    });
    try {
      final identityResponse = await hospitalityApi.getJson(
        'auth/me',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (identityResponse is! Map) {
        throw const FormatException('The account response is invalid.');
      }
      final role = _stringValue(identityResponse, 'role');
      final isOwner = role == 'Owner';
      final isManager = role == 'Manager';
      final results = await Future.wait<dynamic>([
        if (isOwner || isManager)
          hospitalityApi.getRows(
            'suppliers/approval-rules',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
          ),
        if (isOwner || isManager)
          hospitalityApi.getRows(
            'suppliers/approval-delegations',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
          ),
        if (isOwner || isManager)
          hospitalityApi.getRows(
            'auth/users',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
          ),
        hospitalityApi.getRows(
          'suppliers/currencies',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      var index = 0;
      final rules = isOwner || isManager
          ? (results[index++] as List<Map<String, dynamic>>)
                .map(ProcurementApprovalRule.fromJson)
                .toList()
          : <ProcurementApprovalRule>[];
      final delegations = isOwner || isManager
          ? (results[index++] as List<Map<String, dynamic>>)
                .map(ProcurementDelegation.fromJson)
                .toList()
          : <ProcurementDelegation>[];
      final users = isOwner || isManager
          ? (results[index++] as List<Map<String, dynamic>>)
                .map(ProcurementTenantUser.fromJson)
                .where((user) => user.isActive)
                .toList()
          : <ProcurementTenantUser>[];
      final currencies = (results[index] as List<Map<String, dynamic>>)
          .map(ProcurementCurrency.fromJson)
          .toList();
      if (!mounted) return;
      setState(() {
        _isOwner = isOwner;
        _isManager = isManager;
        _rules = rules;
        _delegations = delegations;
        _users = users;
        _currencies = currencies;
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

  Future<void> _createRule() async {
    if (!_isOwner || _busy != null) return;
    if (_currencies.isEmpty) {
      setState(() => _error = 'No supported currencies are available.');
      return;
    }
    final draft = await showModalBottomSheet<_ApprovalRuleDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _ApprovalRuleForm(currencies: _currencies, venueId: widget.venueId),
    );
    if (!mounted || draft == null) return;
    final payload = approvalRuleCreatePayload(
      venueId: draft.venueId,
      departmentCode: draft.departmentCode,
      currencyCode: draft.currencyCode,
      minimumAmount: draft.minimumAmount,
      maximumAmount: draft.maximumAmount,
      priority: draft.priority,
      approvalStep: draft.approvalStep,
      approverRole: draft.approverRole,
    );
    if (!await _confirm(
      'Create approval rule?',
      'New matching requisitions will use this rule at step '
          '${draft.approvalStep} for ${draft.approverRole}. Existing submitted '
          'requests are not changed.',
      'Create rule',
    )) {
      return;
    }
    await _runAction('rule', 'Approval rule created.', () async {
      await hospitalityApi.postJson(
        'suppliers/approval-rules',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: payload,
      );
    });
  }

  Future<void> _createDelegation() async {
    if (!_isOwner || _busy != null) return;
    if (_users.length < 2) {
      setState(() => _error = 'At least two active tenant users are required.');
      return;
    }
    final draft = await showModalBottomSheet<_DelegationDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DelegationForm(users: _users),
    );
    if (!mounted || draft == null) return;
    final payload = approvalDelegationCreatePayload(
      delegatorUserId: draft.delegatorUserId,
      delegateUserId: draft.delegateUserId,
      validFrom: draft.validFrom,
      validTo: draft.validTo,
    );
    if (!await _confirm(
      'Create approval delegation?',
      'This grants ${_emailFor(draft.delegateUserId)} authority to act on '
          'eligible approvals for ${_emailFor(draft.delegatorUserId)} during '
          'the selected period.',
      'Create delegation',
    )) {
      return;
    }
    await _runAction('delegation', 'Approval delegation created.', () async {
      await hospitalityApi.postJson(
        'suppliers/approval-delegations',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: payload,
      );
    });
  }

  Future<void> _endDelegation(ProcurementDelegation delegation) async {
    if (!_isOwner || _busy != null || !delegation.canEnd) return;
    final now = DateTime.now().toUtc();
    final endAt = now.isAfter(delegation.validFrom)
        ? now
        : delegation.validFrom.add(const Duration(seconds: 1));
    if (!await _confirm(
      'End approval delegation?',
      delegation.validFrom.isAfter(now)
          ? 'The scheduled delegation will end one second after it starts, '
                'as the service does not allow ending it before its start time.'
          : 'The delegate will no longer be able to act for the delegator.',
      'End delegation',
    )) {
      return;
    }
    await _runAction('end-${delegation.id}', 'Delegation ended.', () async {
      await hospitalityApi.postJson(
        'suppliers/approval-delegations/${delegation.id}/end',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'validTo': endAt.toIso8601String()},
      );
    });
  }

  Future<void> _runAction(
    String action,
    String successMessage,
    Future<void> Function() run,
  ) async {
    if (_busy != null) return;
    setState(() {
      _busy = action;
      _error = null;
    });
    try {
      await run();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
      await _load(showLoading: false);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = null);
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

  String _emailFor(String id) {
    for (final user in _users) {
      if (user.id == id) return user.email;
    }
    return id;
  }

  String _formatDate(DateTime value) =>
      MaterialLocalizations.of(context).formatMediumDate(value.toLocal());

  String _formatDateTime(DateTime value) =>
      '${_formatDate(value)} · ${TimeOfDay.fromDateTime(value.toLocal()).format(context)}';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Procurement controls'),
      actions: [
        IconButton(
          tooltip: 'Refresh procurement controls',
          onPressed: _loading ? null : () => _load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: () => _load(showLoading: false),
      child: _loading
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: MobileLayout.panelHeight),
                Center(child: CircularProgressIndicator()),
              ],
            )
          : _buildContent(),
    ),
  );

  Widget _buildContent() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(
      MobileSpacing.sectionTop,
      MobileSpacing.sectionTop,
      MobileSpacing.sectionTop,
      MobileSpacing.xlPlus,
    ),
    children: [
      Text(
        _section,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: MobileSpacing.dense),
      Text(
        'Manage the rules and delegated authority used by procurement approvals.',
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: MobilePalette.mutedText),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      if (_error != null) ...[
        _PolicyNotice(message: _error!, isError: true),
        const SizedBox(height: MobileSpacing.buttonVertical),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => _load(),
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
          ),
        ),
      ],
      Wrap(
        spacing: MobileSpacing.xs,
        children: [
          ChoiceChip(
            label: Text('Approval rules (${_rules.length})'),
            selected: _section == 'Approval rules',
            onSelected: (_) => setState(() => _section = 'Approval rules'),
          ),
          ChoiceChip(
            label: Text('Delegations (${_delegations.length})'),
            selected: _section == 'Delegations',
            onSelected: (_) => setState(() => _section = 'Delegations'),
          ),
        ],
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      if (!_isOwner && !_isManager)
        const _PolicyNotice(
          message: 'Procurement controls are available to owners and managers.',
        )
      else if (_section == 'Approval rules')
        _buildRules()
      else
        _buildDelegations(),
    ],
  );

  Widget _buildRules() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (!_isOwner)
        const _PolicyNotice(message: 'Only owners can create approval rules.'),
      if (_isOwner)
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _busy == null && _currencies.isNotEmpty
                ? _createRule
                : null,
            icon: const Icon(Icons.add),
            label: const Text('New rule'),
          ),
        ),
      const SizedBox(height: MobileSpacing.buttonVertical),
      if (_rules.isEmpty)
        const _PolicyNotice(message: 'No approval rules are configured.')
      else
        for (final rule in _rules) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${rule.currencyCode} ${rule.minimumAmount.toStringAsFixed(2)}'
                          ' – ${rule.maximumAmount == null ? 'No upper limit' : rule.maximumAmount!.toStringAsFixed(2)}',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                color: enamel,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                      _PolicyStatus(isActive: rule.isActive),
                    ],
                  ),
                  const SizedBox(height: MobileSpacing.xxsPlus),
                  Text(
                    [
                      'Step ${rule.approvalStep}',
                      rule.approverRole,
                      'Priority ${rule.priority}',
                      rule.venueId == null ? 'All venues' : 'Venue-specific',
                      if (rule.departmentCode?.isNotEmpty == true)
                        rule.departmentCode!,
                    ].join(' · '),
                    style: const TextStyle(color: MobilePalette.mutedText),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildDelegations() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (!_isOwner)
        const _PolicyNotice(
          message: 'Only owners can create or end approval delegations.',
        ),
      if (_isOwner)
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _busy == null && _users.length > 1
                ? _createDelegation
                : null,
            icon: const Icon(Icons.add),
            label: const Text('New delegation'),
          ),
        ),
      const SizedBox(height: MobileSpacing.buttonVertical),
      if (_delegations.isEmpty)
        const _PolicyNotice(
          message: 'No approval delegations have been created.',
        )
      else
        for (final delegation in _delegations) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_emailFor(delegation.delegatorUserId)} → '
                    '${_emailFor(delegation.delegateUserId)}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: MobileSpacing.dense),
                  Text(
                    '${_formatDateTime(delegation.validFrom)} · '
                    '${delegation.validTo == null ? 'No end time' : 'Ends ${_formatDateTime(delegation.validTo!)}'}',
                    style: const TextStyle(color: MobilePalette.mutedText),
                  ),
                  if (_isOwner && delegation.canEnd) ...[
                    const SizedBox(height: MobileSpacing.xs),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton(
                        onPressed: _busy == null
                            ? () => _endDelegation(delegation)
                            : null,
                        child: const Text('End delegation'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );
}

class _ApprovalRuleDraft {
  const _ApprovalRuleDraft({
    required this.venueId,
    required this.departmentCode,
    required this.currencyCode,
    required this.minimumAmount,
    required this.maximumAmount,
    required this.priority,
    required this.approvalStep,
    required this.approverRole,
  });

  final String? venueId;
  final String departmentCode;
  final String currencyCode;
  final double minimumAmount;
  final double? maximumAmount;
  final int priority;
  final int approvalStep;
  final String approverRole;
}

class _ApprovalRuleForm extends StatefulWidget {
  const _ApprovalRuleForm({required this.currencies, required this.venueId});

  final List<ProcurementCurrency> currencies;
  final String? venueId;

  @override
  State<_ApprovalRuleForm> createState() => _ApprovalRuleFormState();
}

class _ApprovalRuleFormState extends State<_ApprovalRuleForm> {
  final _formKey = GlobalKey<FormState>();
  final _department = TextEditingController();
  final _minimum = TextEditingController();
  final _maximum = TextEditingController();
  final _priority = TextEditingController();
  final _step = TextEditingController();
  String? _currencyCode;
  String? _approverRole;
  bool _allVenues = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.currencies.length == 1) {
      _currencyCode = widget.currencies.single.code;
    }
    _allVenues = widget.venueId == null;
  }

  @override
  void dispose() {
    _department.dispose();
    _minimum.dispose();
    _maximum.dispose();
    _priority.dispose();
    _step.dispose();
    super.dispose();
  }

  String? _validateAmount(String? value, {required bool allowEmpty}) {
    final raw = value?.trim() ?? '';
    if (raw.isEmpty && allowEmpty) return null;
    final number = double.tryParse(raw);
    if (number == null || !number.isFinite || number < 0) {
      return 'Enter a nonnegative amount.';
    }
    return null;
  }

  String? _validatePositiveInteger(String? value) {
    final parsed = int.tryParse(value?.trim() ?? '');
    return parsed == null || parsed <= 0 ? 'Enter a positive integer.' : null;
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final maximum = _maximum.text.trim();
    final minimum = double.parse(_minimum.text.trim());
    final maxAmount = maximum.isEmpty ? null : double.parse(maximum);
    if (maxAmount != null && maxAmount <= minimum) {
      setState(() => _error = 'Maximum amount must exceed the minimum.');
      return;
    }
    if (_department.text.trim().length > 80) {
      setState(
        () => _error = 'Department code must be 80 characters or fewer.',
      );
      return;
    }
    Navigator.pop(
      context,
      _ApprovalRuleDraft(
        venueId: _allVenues ? null : widget.venueId,
        departmentCode: _department.text,
        currencyCode: _currencyCode!,
        minimumAmount: minimum,
        maximumAmount: maxAmount,
        priority: int.parse(_priority.text.trim()),
        approvalStep: int.parse(_step.text.trim()),
        approverRole: _approverRole!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        MobileSpacing.lg,
        MobileSpacing.xs,
        MobileSpacing.lg,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Create approval rule',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: MobileSpacing.sm),
              if (widget.venueId != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Apply to all venues'),
                  value: _allVenues,
                  onChanged: (value) => setState(() => _allVenues = value),
                )
              else
                const _PolicyNotice(
                  message: 'This rule applies to all venues.',
                ),
              DropdownButtonFormField<String>(
                initialValue: _currencyCode,
                decoration: const InputDecoration(labelText: 'Currency'),
                items: [
                  for (final currency in widget.currencies)
                    DropdownMenuItem(
                      value: currency.code,
                      child: Text('${currency.code} — ${currency.name}'),
                    ),
                ],
                onChanged: (value) => setState(() => _currencyCode = value),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                controller: _department,
                decoration: const InputDecoration(
                  labelText: 'Department scope (optional)',
                ),
                validator: (value) => (value?.trim().length ?? 0) > 80
                    ? 'Use 80 characters or fewer.'
                    : null,
              ),
              const SizedBox(height: MobileSpacing.xs),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _minimum,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Minimum amount',
                      ),
                      validator: (value) =>
                          _validateAmount(value, allowEmpty: false),
                    ),
                  ),
                  const SizedBox(width: MobileSpacing.xs),
                  Expanded(
                    child: TextFormField(
                      controller: _maximum,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Maximum (optional)',
                      ),
                      validator: (value) =>
                          _validateAmount(value, allowEmpty: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MobileSpacing.xs),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _priority,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Priority'),
                      validator: _validatePositiveInteger,
                    ),
                  ),
                  const SizedBox(width: MobileSpacing.xs),
                  Expanded(
                    child: TextFormField(
                      controller: _step,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Approval step',
                      ),
                      validator: _validatePositiveInteger,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MobileSpacing.xs),
              DropdownButtonFormField<String>(
                initialValue: _approverRole,
                decoration: const InputDecoration(labelText: 'Approver role'),
                items: const [
                  DropdownMenuItem(value: 'Owner', child: Text('Owner')),
                  DropdownMenuItem(value: 'Manager', child: Text('Manager')),
                  DropdownMenuItem(value: 'Staff', child: Text('Staff')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _approverRole = value);
                },
                validator: (value) =>
                    value == null ? 'Select an approver role.' : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: MobileSpacing.xs),
                _PolicyNotice(message: _error!, isError: true),
              ],
              const SizedBox(height: MobileSpacing.fieldInset),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Dismiss'),
                  ),
                  const SizedBox(width: MobileSpacing.xs),
                  FilledButton(
                    onPressed: _save,
                    child: const Text('Review rule'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DelegationDraft {
  const _DelegationDraft({
    required this.delegatorUserId,
    required this.delegateUserId,
    required this.validFrom,
    required this.validTo,
  });

  final String delegatorUserId;
  final String delegateUserId;
  final DateTime validFrom;
  final DateTime? validTo;
}

class _DelegationForm extends StatefulWidget {
  const _DelegationForm({required this.users});

  final List<ProcurementTenantUser> users;

  @override
  State<_DelegationForm> createState() => _DelegationFormState();
}

class _DelegationFormState extends State<_DelegationForm> {
  String? _delegatorId;
  String? _delegateId;
  DateTime _validFrom = DateTime.now().add(const Duration(minutes: 5));
  DateTime? _validTo;
  String? _error;

  Future<DateTime?> _chooseDateTime(DateTime? current) async {
    final now = DateTime.now();
    final base = current ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(base.year, base.month, base.day),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 10),
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  String _formatDateTime(DateTime value) =>
      '${MaterialLocalizations.of(context).formatMediumDate(value)} · '
      '${TimeOfDay.fromDateTime(value).format(context)}';

  void _save() {
    if (_delegatorId == null || _delegateId == null) {
      setState(() => _error = 'Select both the delegator and delegate.');
      return;
    }
    if (_delegatorId == _delegateId) {
      setState(
        () => _error = 'Delegator and delegate must be different users.',
      );
      return;
    }
    if (_validTo != null && !_validTo!.isAfter(_validFrom)) {
      setState(() => _error = 'The end time must be after the start time.');
      return;
    }
    Navigator.pop(
      context,
      _DelegationDraft(
        delegatorUserId: _delegatorId!,
        delegateUserId: _delegateId!,
        validFrom: _validFrom,
        validTo: _validTo,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        MobileSpacing.lg,
        MobileSpacing.xs,
        MobileSpacing.lg,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Create approval delegation',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: enamel,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: MobileSpacing.sm),
            DropdownButtonFormField<String>(
              initialValue: _delegatorId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Delegator'),
              items: [
                for (final user in widget.users)
                  DropdownMenuItem(
                    value: user.id,
                    child: Text('${user.email} · ${user.role}'),
                  ),
              ],
              onChanged: (value) => setState(() => _delegatorId = value),
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _delegateId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Delegate'),
              items: [
                for (final user in widget.users)
                  DropdownMenuItem(
                    value: user.id,
                    child: Text('${user.email} · ${user.role}'),
                  ),
              ],
              onChanged: (value) => setState(() => _delegateId = value),
            ),
            const SizedBox(height: MobileSpacing.xs),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Valid from'),
              subtitle: Text(_formatDateTime(_validFrom)),
              trailing: const Icon(Icons.edit_calendar_outlined),
              onTap: () async {
                final selected = await _chooseDateTime(_validFrom);
                if (selected != null && mounted) {
                  setState(() {
                    _validFrom = selected;
                    _error = null;
                  });
                }
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Valid to'),
              subtitle: Text(
                _validTo == null ? 'No end time' : _formatDateTime(_validTo!),
              ),
              trailing: Wrap(
                children: [
                  if (_validTo != null)
                    IconButton(
                      tooltip: 'Clear end time',
                      onPressed: () => setState(() {
                        _validTo = null;
                        _error = null;
                      }),
                      icon: const Icon(Icons.clear),
                    ),
                  IconButton(
                    tooltip: 'Choose end time',
                    onPressed: () async {
                      final selected = await _chooseDateTime(_validTo);
                      if (selected != null && mounted) {
                        setState(() {
                          _validTo = selected;
                          _error = null;
                        });
                      }
                    },
                    icon: const Icon(Icons.edit_calendar_outlined),
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: MobileSpacing.xs),
              _PolicyNotice(message: _error!, isError: true),
            ],
            const SizedBox(height: MobileSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Dismiss'),
                ),
                const SizedBox(width: MobileSpacing.xs),
                FilledButton(
                  onPressed: _save,
                  child: const Text('Review delegation'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _PolicyStatus extends StatelessWidget {
  const _PolicyStatus({required this.isActive});

  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final color = isActive
        ? MobilePalette.strongSuccessText
        : MobilePalette.mutedText;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(MobileRadius.dialog),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MobileSpacing.buttonVertical,
          vertical: MobileSpacing.dense,
        ),
        child: Text(
          isActive ? 'Active' : 'Inactive',
          style: TextStyle(
            color: color,
            fontSize: MobileTypography.bodySmall,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _PolicyNotice extends StatelessWidget {
  const _PolicyNotice({required this.message, this.isError = false});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final color = isError
        ? Theme.of(context).colorScheme.error
        : MobilePalette.mutedText;
    return Container(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(MobileRadius.compactLarge),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.info_outline,
            color: color,
            size: MobileIconSize.medium,
          ),
          const SizedBox(width: MobileSpacing.buttonVertical),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: color,
                height: MobileTypography.bodyLineHeight,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String? _stringValue(Map value, String key) {
  final item = value[key];
  return item is String && item.isNotEmpty ? item : null;
}
