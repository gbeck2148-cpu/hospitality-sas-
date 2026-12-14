import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class MealContractOperationsScreen extends StatefulWidget {
  const MealContractOperationsScreen({
    super.key,
    required this.session,
    this.initialTab = 'plans',
    this.api,
  });

  final MobileSession session;
  final String initialTab;
  final HospitalityApi? api;

  @override
  State<MealContractOperationsScreen> createState() =>
      _MealContractOperationsScreenState();
}

class _MealContractOperationsScreenState
    extends State<MealContractOperationsScreen>
    with SingleTickerProviderStateMixin {
  static const _weekdayOptions = <String, String>{
    'MONDAY': 'Monday',
    'TUESDAY': 'Tuesday',
    'WEDNESDAY': 'Wednesday',
    'THURSDAY': 'Thursday',
    'FRIDAY': 'Friday',
    'SATURDAY': 'Saturday',
    'SUNDAY': 'Sunday',
  };
  static const _tabs = [
    'Plans',
    'Schedules',
    'Meal types',
    'Entities',
    'Members',
    'Billing',
    'Kitchen',
  ];
  late final TabController _tabController;
  late final HospitalityApi _api;
  late int _selectedTab;
  List<Map<String, dynamic>> _entities = [];
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _schedules = [];
  List<Map<String, dynamic>> _mealTypes = [];
  List<Map<String, dynamic>> _members = [];
  List<Map<String, dynamic>> _adminLinks = [];
  List<Map<String, dynamic>> _proposals = [];
  List<Map<String, dynamic>> _invoices = [];
  List<Map<String, dynamic>> _ledger = [];
  List<Map<String, dynamic>> _partners = [];
  Map<String, dynamic>? _paymentOptions;
  String? _paymentOptionsError;
  Map<String, dynamic>? _selectedEntity;
  Map<String, dynamic>? _balance;
  Map<String, dynamic>? _kitchenSummary;
  Map<String, dynamic>? _lastTopUp;
  DateTime _kitchenDate = DateTime.now();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  HospitalityApi get _client => widget.api ?? _api;

  @override
  void initState() {
    super.initState();
    _api = hospitalityApi;
    final normalized = widget.initialTab.trim().toLowerCase();
    _selectedTab = _tabs.indexWhere((tab) => tab.toLowerCase() == normalized);
    if (_selectedTab < 0) _selectedTab = 0;
    _tabController = TabController(
      length: _tabs.length,
      initialIndex: _selectedTab,
      vsync: this,
    )..addListener(_onTabChanged);
    _loadWorkspace();
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_onTabChanged)
      ..dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (mounted && _selectedTab != _tabController.index) {
      setState(() => _selectedTab = _tabController.index);
    }
  }

  Future<dynamic> _get(String path, {Map<String, String> query = const {}}) =>
      _client.getJson(
        'meal-booking/$path',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: query,
      );

  Future<List<Map<String, dynamic>>> _rows(
    String path, {
    Map<String, String> query = const {},
  }) => _client.getRows(
    'meal-booking/$path',
    principal: ApiPrincipal.tenant,
    tenant: widget.session.tenant,
    query: query,
  );

  Future<dynamic> _post(String path, Map<String, dynamic> body) =>
      _client.postJson(
        'meal-booking/$path',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: body,
      );

  Future<dynamic> _put(String path, Map<String, dynamic> body) =>
      _client.putJson(
        'meal-booking/$path',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: body,
      );

  Future<dynamic> _delete(String path) => _client.deleteJson(
    'meal-booking/$path',
    principal: ApiPrincipal.tenant,
    tenant: widget.session.tenant,
  );

  String? get _entityId => _value(_selectedEntity, 'id');

  List<_TopUpMethod> get _topUpMethods {
    final options = _paymentOptions;
    if (options == null) return [];
    final hostedCardCheckout = _truth(options, 'supportsHostedCardCheckout');
    final methods = _partners
        .map((partner) {
          final type = (_value(partner, 'accountType') ?? '').toLowerCase();
          return _TopUpMethod(
            partnerCode: _value(partner, 'code') ?? '',
            accountType: type,
            label:
                _value(partner, 'name') ??
                _value(partner, 'code') ??
                (type == 'card' ? 'Card' : 'Mobile money'),
            hostedCheckout: hostedCardCheckout && type == 'card',
          );
        })
        .where((method) => method.partnerCode.isNotEmpty)
        .toList();
    if (hostedCardCheckout &&
        !methods.any((method) => method.accountType == 'card')) {
      methods.insert(
        0,
        const _TopUpMethod(
          partnerCode: '',
          accountType: 'card',
          label: 'Card · secure checkout',
          hostedCheckout: true,
        ),
      );
    }
    return methods;
  }

  String? _configuredMealCurrency([Map<String, dynamic>? current]) {
    final currentCurrency = _value(current, 'currency');
    if (currentCurrency != null && currentCurrency.trim().isNotEmpty) {
      return currentCurrency.trim().toUpperCase();
    }
    for (final record in _schedules) {
      final currency = _value(record, 'currencyCode');
      if (currency != null && currency.trim().isNotEmpty) {
        return currency.trim().toUpperCase();
      }
    }
    for (final record in _entities) {
      final currency = _value(record, 'currency');
      if (currency != null && currency.trim().isNotEmpty) {
        return currency.trim().toUpperCase();
      }
    }
    for (final record in _plans) {
      final currency = _value(record, 'currency');
      if (currency != null && currency.trim().isNotEmpty) {
        return currency.trim().toUpperCase();
      }
    }
    return null;
  }

  Future<void> _loadWorkspace({String? preferredEntityId}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<List<Map<String, dynamic>>>([
        _rows('entities'),
        _rows('plans'),
        _rows('schedules'),
        _rows('meal-types'),
      ]);
      if (!mounted) return;
      final entities = results[0];
      final selected = entities.where(
        (entity) => _value(entity, 'id') == (preferredEntityId ?? _entityId),
      );
      setState(() {
        _entities = entities;
        _plans = results[1];
        _schedules = results[2];
        _mealTypes = results[3];
        _selectedEntity = selected.firstOrNull;
        _loading = false;
      });
      await _loadEntityWorkspace();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _safeError(error);
        _loading = false;
      });
    }
  }

  Future<void> _loadEntityWorkspace() async {
    final id = _entityId;
    if (id == null) {
      setState(() {
        _members = [];
        _adminLinks = [];
        _proposals = [];
        _invoices = [];
        _ledger = [];
        _balance = null;
        _partners = [];
        _paymentOptions = null;
        _paymentOptionsError = null;
      });
      return;
    }
    setState(() {
      _partners = [];
      _paymentOptions = null;
      _paymentOptionsError = null;
    });
    try {
      final data = await Future.wait<dynamic>([
        _rows('entities/$id/members'),
        _rows('entities/$id/admin-access-links'),
        _rows('entities/$id/contract-proposals'),
        _rows('entities/$id/invoices'),
        _rows('entities/$id/ledger'),
        _get('entities/$id/balance'),
        _loadPaymentOptions(id),
      ]);
      if (!mounted || id != _entityId) return;
      final paymentOptions = data[6] as _CollectionOptionsLoad;
      final rawPartners = paymentOptions.options?['partners'];
      setState(() {
        _members = data[0] as List<Map<String, dynamic>>;
        _adminLinks = data[1] as List<Map<String, dynamic>>;
        _proposals = data[2] as List<Map<String, dynamic>>;
        _invoices = data[3] as List<Map<String, dynamic>>;
        _ledger = data[4] as List<Map<String, dynamic>>;
        _balance = data[5] is Map
            ? Map<String, dynamic>.from(data[5] as Map)
            : null;
        _paymentOptions = paymentOptions.options;
        _paymentOptionsError = paymentOptions.error;
        _partners = rawPartners is List
            ? rawPartners
                  .whereType<Map>()
                  .map((partner) => Map<String, dynamic>.from(partner))
                  .toList()
            : [];
      });
    } catch (error) {
      if (!mounted) return;
      _notify(_safeError(error), isError: true);
    }
  }

  Future<_CollectionOptionsLoad> _loadPaymentOptions(String id) async {
    try {
      final response = await _get('entities/$id/payment-options');
      if (response is! Map || response['partners'] is! List) {
        return const _CollectionOptionsLoad(
          null,
          'The tenant payment options response was invalid.',
        );
      }
      return _CollectionOptionsLoad(Map<String, dynamic>.from(response), null);
    } on ApiFailure catch (error) {
      return _CollectionOptionsLoad(null, error.message);
    }
  }

  Future<void> _loadKitchenSummary() async {
    try {
      final value = await _get(
        'kitchen/summary',
        query: {'date': _date(_kitchenDate)},
      );
      if (!mounted) return;
      setState(() {
        _kitchenSummary = value is Map
            ? Map<String, dynamic>.from(value)
            : null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _kitchenSummary = null);
      _notify(_safeError(error), isError: true);
    }
  }

  Future<void> _run(
    Future<dynamic> Function() action, {
    String success = 'Saved.',
    bool reloadWorkspace = false,
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
      if (!mounted) return;
      _notify(success);
      if (reloadWorkspace) {
        await _loadWorkspace(preferredEntityId: _entityId);
      } else {
        await _loadEntityWorkspace();
      }
    } catch (error) {
      if (mounted) _notify(_safeError(error), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirm(
    String title,
    String message,
    Future<void> Function() action,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (confirmed == true) await action();
  }

  void _notify(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
        ),
      );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Meal contracts'),
      bottom: TabBar(
        controller: _tabController,
        isScrollable: true,
        tabs: _tabs.map((tab) => Tab(text: tab)).toList(),
      ),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _loading ? null : () => _loadWorkspace(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _errorPanel(_error!, () => _loadWorkspace())
        : TabBarView(
            controller: _tabController,
            children: [
              _plansPage(),
              _schedulesPage(),
              _mealTypesPage(),
              _entitiesPage(),
              _membersPage(),
              _billingPage(),
              _kitchenPage(),
            ],
          ),
  );

  Widget _plansPage() => _page(
    title: 'Contract meal plans',
    subtitle: 'Set tenant-wide plan terms, allowances and active days.',
    action: _action('New plan', () => _editPlan()),
    children: _plans.isEmpty
        ? [_empty('No contract plans yet.')]
        : _plans
              .map(
                (plan) => _recordCard(
                  _value(plan, 'name') ?? 'Meal plan',
                  '${_value(plan, 'entityType') ?? '—'} · ${_value(plan, 'billingMode') ?? '—'} · ${_value(plan, 'currency') ?? ''} ${_value(plan, 'creditLimit') ?? '0'}',
                  trailing: _actions([
                    _menuAction('Edit', () => _editPlan(plan)),
                    _menuAction(
                      'Deactivate',
                      () => _confirm(
                        'Deactivate plan?',
                        'Entities assigned to this plan may be affected.',
                        () => _run(
                          () async => _post(
                            'plans/${_value(plan, 'id')}/deactivate',
                            {},
                          ),
                          success: 'Plan deactivated.',
                          reloadWorkspace: true,
                        ),
                      ),
                    ),
                  ]),
                ),
              )
              .toList(),
  );

  Widget _schedulesPage() => _page(
    title: 'Meal schedules',
    subtitle: 'Schedule meal availability by date, meal type and weekday.',
    action: _action('New schedule', () => _editSchedule()),
    children: _schedules.isEmpty
        ? [_empty('No meal schedules yet.')]
        : _schedules
              .map(
                (schedule) => _recordCard(
                  _value(schedule, 'name') ?? 'Schedule',
                  '${_value(schedule, 'mealType') ?? '—'} · ${_value(schedule, 'validFrom') ?? ''} – ${_value(schedule, 'validTo') ?? ''} · ${_value(schedule, 'status') ?? ''}',
                  trailing: _actions([
                    _menuAction('Edit', () => _editSchedule(schedule)),
                    if (_value(schedule, 'status')?.toUpperCase() !=
                        'PUBLISHED')
                      _menuAction(
                        'Publish',
                        () => _confirm(
                          'Publish schedule?',
                          'Publishing makes this schedule available for meal booking.',
                          () => _run(
                            () async => _post(
                              'schedules/${_value(schedule, 'id')}/publish',
                              {},
                            ),
                            success: 'Schedule published.',
                            reloadWorkspace: true,
                          ),
                        ),
                      ),
                    _menuAction(
                      'Delete',
                      () => _confirm(
                        'Delete schedule?',
                        'This schedule will be permanently removed.',
                        () => _run(
                          () async =>
                              _delete('schedules/${_value(schedule, 'id')}'),
                          success: 'Schedule deleted.',
                          reloadWorkspace: true,
                        ),
                      ),
                    ),
                  ]),
                ),
              )
              .toList(),
  );

  Widget _mealTypesPage() => _page(
    title: 'Meal types',
    subtitle: 'Maintain the meal type options used by schedules and ordering.',
    action: _action('New meal type', () => _editMealType()),
    children: _mealTypes.isEmpty
        ? [_empty('No meal types are configured.')]
        : _mealTypes
              .map(
                (item) => _recordCard(
                  _value(item, 'displayName') ??
                      _value(item, 'code') ??
                      'Meal type',
                  'Code: ${_value(item, 'code') ?? '—'} · Sort: ${_value(item, 'sortOrder') ?? 0} · ${_truth(item, 'isActive') ? 'Active' : 'Inactive'}',
                  trailing: _action('Edit', () => _editMealType(item)),
                ),
              )
              .toList(),
  );

  Widget _entitiesPage() => _page(
    title: 'Contract entities',
    subtitle:
        'Choose an entity for member, access, invoice and ledger operations.',
    children: [
      if (_entities.isNotEmpty) _entityPicker(),
      if (_entities.isEmpty)
        _empty('No contract entities are available in this tenant.'),
      if (_selectedEntity != null) ...[
        _sectionTitle('Admin access links'),
        _action('Create admin link', _createAdminLink),
        if (_adminLinks.isEmpty) _empty('No admin links.'),
        ..._adminLinks.map(
          (link) => _recordCard(
            'Admin access link',
            'Created ${_value(link, 'createdAt') ?? '—'} · Expires ${_value(link, 'expiresAt') ?? '—'} · ${_adminLinkActive(link) ? 'Active' : 'Revoked or expired'}',
            trailing: _adminLinkActive(link)
                ? _action(
                    'Revoke',
                    () => _confirm(
                      'Revoke admin link?',
                      'The link will no longer provide access.',
                      () => _run(
                        () async => _delete(
                          'entities/$_entityId/admin-access-links/${_value(link, 'id')}',
                        ),
                        success: 'Admin link revoked.',
                      ),
                    ),
                  )
                : null,
          ),
        ),
        _sectionTitle('Contract proposals'),
        if (_proposals.isEmpty) _empty('No proposals awaiting review.'),
        ..._proposals.map(_proposalCard),
      ],
    ],
  );

  Widget _membersPage() => _page(
    title: 'Entity members',
    subtitle: 'Manage member details, dietary preferences and bulk imports.',
    header: _entityPicker(),
    action: _entityId == null
        ? null
        : _action('Add member', () => _editMember()),
    children: [
      if (_entityId == null)
        _empty('Create or select a contract entity first.'),
      if (_entityId != null) _action('Bulk import members', _bulkImport),
      if (_members.isEmpty && _entityId != null)
        _empty('No members in this entity.'),
      ..._members.map(
        (member) => _recordCard(
          '${_value(member, 'firstName') ?? ''} ${_value(member, 'lastName') ?? ''}'
              .trim(),
          '${_value(member, 'email') ?? _value(member, 'phone') ?? 'No contact details'} · ${_truth(member, 'isActive') ? 'Active' : 'Inactive'}',
          trailing: _actions([
            _menuAction('Edit member', () => _editMember(member)),
            _menuAction('Preferences', () => _editPreferences(member)),
            _menuAction(
              'Delete',
              () => _confirm(
                'Delete member?',
                'This removes the member from this contract entity.',
                () => _run(
                  () async => _delete(
                    'entities/$_entityId/members/${_value(member, 'id')}',
                  ),
                  success: 'Member deleted.',
                ),
              ),
            ),
          ]),
        ),
      ),
    ],
  );

  Widget _billingPage() => _page(
    title: 'Invoices and credits',
    subtitle:
        'Generate invoices, reconcile payments and monitor entity credit.',
    header: _entityPicker(),
    action: _entityId == null
        ? null
        : _action('Generate invoice', _generateInvoice),
    children: [
      if (_entityId == null)
        _empty('Create or select a contract entity first.'),
      if (_entityId != null) ...[
        _recordCard(
          'Credit balance',
          '${_value(_balance, 'balance') ?? _value(_selectedEntity, 'creditBalance') ?? '0'} ${_value(_selectedEntity, 'currency') ?? ''}',
        ),
        if (_topUpMethods.isNotEmpty) _action('Top up', _createTopUp),
        if (_paymentOptionsError != null)
          _empty(
            'Could not load tenant payment settings: $_paymentOptionsError',
          ),
        if (_paymentOptionsError == null &&
            _paymentOptions != null &&
            _topUpMethods.isEmpty)
          _empty(
            'No active collection methods are configured for this tenant.',
          ),
        if (_lastTopUp != null)
          _recordCard(
            'Latest top-up',
            '${_value(_lastTopUp, 'status') ?? 'Pending'} · ${_value(_lastTopUp, 'amount') ?? ''} ${_value(_lastTopUp, 'currency') ?? ''}',
          ),
        if (_value(_lastTopUp, 'id') != null)
          _action('Refresh status', _refreshTopUp),
        _sectionTitle('Invoices'),
        if (_invoices.isEmpty) _empty('No invoices yet.'),
        ..._invoices.map(_invoiceCard),
        _sectionTitle('Credit ledger'),
        if (_ledger.isEmpty) _empty('No credit ledger entries.'),
        ..._ledger.map(
          (entry) => _recordCard(
            _value(entry, 'description') ??
                _value(entry, 'type') ??
                'Ledger entry',
            '${_value(entry, 'amount') ?? ''} ${_value(entry, 'currency') ?? ''} · ${_value(entry, 'createdAt') ?? ''}',
          ),
        ),
        _sectionTitle('Collection partners'),
        if (_partners.isEmpty) _empty('No collection partners were returned.'),
        ..._partners.map(
          (partner) => _recordCard(
            _value(partner, 'name') ??
                _value(partner, 'paypartnerCode') ??
                'Partner',
            '${_value(partner, 'paypartnerCode') ?? _value(partner, 'code') ?? ''} · ${_value(partner, 'transType') ?? _value(partner, 'accountType') ?? ''}',
          ),
        ),
      ],
    ],
  );

  Widget _kitchenPage() => _page(
    title: 'Kitchen daily summary',
    subtitle: 'Review meal demand by selected date.',
    action: _action('Choose date', _chooseKitchenDate),
    children: [
      _recordCard('Date', _date(_kitchenDate)),
      _action('Load summary', _loadKitchenSummary),
      if (_kitchenSummary == null)
        _empty('Choose a date and load the summary.'),
      if (_kitchenSummary != null) ...[
        for (final entry in _kitchenSummary!.entries)
          if (entry.value is! List && entry.value is! Map)
            _recordCard(_humanize(entry.key), '${entry.value ?? '—'}'),
        for (final entry in _kitchenSummary!.entries)
          if (entry.value is List)
            ..._summaryRows(entry.key, entry.value as List),
      ],
    ],
  );

  List<Widget> _summaryRows(String key, List<dynamic> values) => [
    _sectionTitle(_humanize(key)),
    ...values.whereType<Map>().map(
      (row) => _recordCard(
        _value(Map<String, dynamic>.from(row), 'mealType') ??
            _value(Map<String, dynamic>.from(row), 'name') ??
            'Summary item',
        row.entries
            .where((entry) => entry.value is! Map && entry.value is! List)
            .map((entry) => '${_humanize(entry.key)}: ${entry.value}')
            .join(' · '),
      ),
    ),
  ];

  Widget _page({
    required String title,
    required String subtitle,
    Widget? header,
    Widget? action,
    required List<Widget> children,
  }) => RefreshIndicator(
    onRefresh: _loadWorkspace,
    child: ListView(
      padding: const EdgeInsets.all(MobileSpacing.md),
      children: [
        Text(title, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: MobileSpacing.xxs),
        Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
        if (header != null) ...[
          const SizedBox(height: MobileSpacing.fieldInset),
          header,
        ],
        if (action != null) ...[
          const SizedBox(height: MobileSpacing.sm),
          action,
        ],
        const SizedBox(height: MobileSpacing.xs),
        ...children,
      ],
    ),
  );

  Widget _entityPicker() => DropdownButtonFormField<String>(
    key: ValueKey(_entityId),
    initialValue: _entityId,
    decoration: const InputDecoration(labelText: 'Contract entity'),
    items: _entities
        .map(
          (entity) => DropdownMenuItem(
            value: _value(entity, 'id'),
            child: Text(_value(entity, 'name') ?? 'Entity'),
          ),
        )
        .where((item) => item.value != null)
        .toList(),
    onChanged: (id) {
      final match = _entities.where((entity) => _value(entity, 'id') == id);
      if (match.isEmpty) return;
      setState(() {
        _selectedEntity = match.first;
        _members = [];
        _adminLinks = [];
        _proposals = [];
        _invoices = [];
        _ledger = [];
      });
      _loadEntityWorkspace();
    },
  );

  Widget _recordCard(String title, String subtitle, {Widget? trailing}) => Card(
    child: ListTile(
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: trailing,
      isThreeLine: subtitle.length > 68,
    ),
  );

  Widget _empty(String message) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.fieldInset),
    child: Text(message, style: Theme.of(context).textTheme.bodyMedium),
  );

  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(
      top: MobileSpacing.sectionTop,
      bottom: MobileSpacing.xxs,
    ),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _action(String label, VoidCallback? onPressed) =>
      OutlinedButton(onPressed: _saving ? null : onPressed, child: Text(label));

  Widget _actions(List<PopupMenuEntry<String>> items) =>
      PopupMenuButton<String>(
        itemBuilder: (_) => items,
        icon: const Icon(Icons.more_vert),
      );

  PopupMenuItem<String> _menuAction(String label, VoidCallback action) =>
      PopupMenuItem<String>(value: label, onTap: action, child: Text(label));

  Widget _errorPanel(String error, VoidCallback retry) => Center(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(error, textAlign: TextAlign.center),
          const SizedBox(height: MobileSpacing.sm),
          OutlinedButton(onPressed: retry, child: const Text('Try again')),
        ],
      ),
    ),
  );

  Widget _proposalCard(Map<String, dynamic> proposal) {
    final status = (_value(proposal, 'status') ?? '').toUpperCase();
    return _recordCard(
      _value(proposal, 'name') ?? 'Contract proposal',
      '${status.isEmpty ? 'Pending review' : status} · ${_value(proposal, 'createdAt') ?? ''}',
      trailing: status == 'PENDING' || status == 'SUBMITTED'
          ? PopupMenuButton<String>(
              onSelected: (decision) =>
                  _reviewProposal(proposal, approve: decision == 'approve'),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'approve', child: Text('Approve')),
                PopupMenuItem(value: 'decline', child: Text('Decline')),
              ],
              icon: const Icon(Icons.rate_review_outlined),
            )
          : null,
    );
  }

  Widget _invoiceCard(Map<String, dynamic> invoice) {
    final id = _value(invoice, 'id');
    final status = (_value(invoice, 'status') ?? '').toUpperCase();
    final actions = <PopupMenuEntry<String>>[];
    if (status != 'PAID' && status != 'CANCELLED') {
      actions.add(_menuAction('Mark paid', () => _markInvoicePaid(invoice)));
      actions.add(
        _menuAction(
          'Cancel',
          () => _confirm(
            'Cancel invoice?',
            'This cannot be undone.',
            () => _run(
              () async => _post('entities/$_entityId/invoices/$id/cancel', {}),
              success: 'Invoice cancelled.',
            ),
          ),
        ),
      );
    }
    return _recordCard(
      _value(invoice, 'invoiceNumber') ?? 'Invoice',
      '${_value(invoice, 'status') ?? '—'} · ${_value(invoice, 'totalAmount') ?? _value(invoice, 'amount') ?? '—'} ${_value(invoice, 'currency') ?? ''} · Due ${_value(invoice, 'dueDate') ?? '—'}',
      trailing: actions.isEmpty ? null : _actions(actions),
    );
  }

  Future<void> _editPlan([Map<String, dynamic>? current]) async {
    final currency = _configuredMealCurrency(current);
    final fields = await _showFields(
      title: current == null ? 'Create meal plan' : 'Update meal plan',
      fields: [
        _Input(
          'name',
          'Plan name',
          _value(current, 'name') ?? '',
          required: true,
        ),
        _Input(
          'description',
          'Description',
          _value(current, 'description') ?? '',
        ),
        _Input(
          'entityType',
          'Entity type',
          _value(current, 'entityType') ?? '',
          required: true,
          options: const {
            'CORPORATE': 'Corporate',
            'FAMILY': 'Family',
            'OTHER': 'Other',
          },
        ),
        _Input(
          'billingMode',
          'Billing mode',
          _value(current, 'billingMode') ?? '',
          required: true,
          options: const {
            'PREPAID': 'Prepaid · credits first',
            'POSTPAID': 'Postpaid · invoice later',
            'PAY_AS_YOU_EAT': 'Pay as you eat',
          },
        ),
        _Input(
          'creditLimit',
          'Credit limit',
          _value(current, 'creditLimit') ?? '',
          numeric: true,
          minimum: 0,
          helperText: 'Postpaid plans require a positive credit limit.',
        ),
        _Input(
          'currency',
          'Currency code',
          currency ?? '',
          required: true,
          helperText: 'Use the tenant-configured ISO 4217 currency.',
        ),
        _Input(
          'allowanceAmount',
          'Allowance amount',
          _value(current, 'allowanceAmount') ?? '',
          numeric: true,
          minimum: 0,
        ),
        _Input(
          'allowancePeriod',
          'Allowance period (optional)',
          _value(current, 'allowancePeriod') ?? '',
          options: const {
            '': 'No period limit',
            'DAILY': 'Daily',
            'WEEKLY': 'Weekly',
            'MONTHLY': 'Monthly',
          },
        ),
        _Input(
          'cutoffHoursBefore',
          'Cut-off hours before',
          _value(current, 'cutoffHoursBefore') ?? '',
          numeric: true,
          wholeNumber: true,
          required: true,
          minimum: 0,
          maximum: 168,
        ),
        _Input(
          'mealTimesPerWeek',
          'Meals per week (optional)',
          _value(current, 'mealTimesPerWeek') ?? '',
          numeric: true,
          wholeNumber: true,
          minimum: 1,
        ),
        _Input(
          'mealTimesPerMonth',
          'Meals per month (optional)',
          _value(current, 'mealTimesPerMonth') ?? '',
          numeric: true,
          wholeNumber: true,
          minimum: 1,
        ),
        _Input(
          'activeDays',
          'Available days',
          _value(current, 'activeDays') ?? '',
          options: _weekdayOptions,
          multipleOptions: true,
          required: true,
        ),
      ],
      switches: {'allowExcessCopay': _truth(current, 'allowExcessCopay')},
    );
    if (fields == null) return;
    final body = _MealPlanRequest.fromFields(
      fields,
      active: current == null || _truth(current, 'isActive'),
    ).toJson();
    await _run(
      () async => current == null
          ? _post('plans', body)
          : _put('plans/${_value(current, 'id')}', body),
      success: current == null ? 'Meal plan created.' : 'Meal plan updated.',
      reloadWorkspace: true,
    );
  }

  Future<void> _editSchedule([Map<String, dynamic>? current]) async {
    final mealTypeOptions = {
      for (final mealType in _mealTypes)
        if (_truth(mealType, 'isActive') && _value(mealType, 'code') != null)
          _value(mealType, 'code')!:
              _value(mealType, 'displayName') ?? _value(mealType, 'code')!,
    };
    final currentMealType = _value(current, 'mealType');
    if (mealTypeOptions.isEmpty && currentMealType == null) {
      _notify(
        'Add an active meal type before creating a schedule.',
        isError: true,
      );
      return;
    }
    if (currentMealType != null &&
        !mealTypeOptions.containsKey(currentMealType)) {
      mealTypeOptions[currentMealType] = '$currentMealType · inactive';
    }
    final from = _dateOnly(_value(current, 'validFrom'));
    final to = _dateOnly(_value(current, 'validTo'));
    final fields = await _showFields(
      title: current == null ? 'Create schedule' : 'Update schedule',
      fields: [
        _Input(
          'name',
          'Schedule name',
          _value(current, 'name') ?? '',
          required: true,
        ),
        _Input(
          'validFrom',
          'Valid from',
          from == null ? '' : _date(from),
          dateOnly: true,
          required: true,
        ),
        _Input(
          'validTo',
          'Valid to',
          to == null ? '' : _date(to),
          dateOnly: true,
          required: true,
          notBefore: 'validFrom',
          notBeforeLabel: 'Valid from',
        ),
        _Input(
          'activeDays',
          'Available days',
          _value(current, 'activeDays') ?? '',
          options: _weekdayOptions,
          multipleOptions: true,
        ),
        _Input(
          'mealType',
          'Meal type',
          _value(current, 'mealType') ?? '',
          options: mealTypeOptions,
          required: true,
        ),
        _Input(
          'shiftPattern',
          'Shift pattern (optional)',
          _value(current, 'shiftPattern') ?? '',
        ),
        _Input(
          'menuItemName',
          'Menu item name (optional)',
          _firstMenuName(current),
        ),
        _Input(
          'menuItemPrice',
          'Menu item price (optional)',
          _firstMenuPrice(current),
          numeric: true,
          minimum: 0,
        ),
      ],
    );
    if (fields == null) return;
    final body = _ScheduleRequest.fromFields(
      fields,
      update: current != null,
    ).toJson();
    await _run(
      () async => current == null
          ? _post('schedules', body)
          : _put('schedules/${_value(current, 'id')}', body),
      success: current == null ? 'Schedule created.' : 'Schedule updated.',
      reloadWorkspace: true,
    );
  }

  Future<void> _editMealType([Map<String, dynamic>? current]) async {
    final values = await _showFields(
      title: current == null ? 'Create meal type' : 'Update meal type',
      fields: [
        _Input(
          'displayName',
          'Display name',
          _value(current, 'displayName') ?? '',
          required: true,
        ),
        _Input(
          'sortOrder',
          'Sort order',
          '${_value(current, 'sortOrder') ?? 0}',
          numeric: true,
          wholeNumber: true,
          minimum: 0,
        ),
      ],
      switches: current == null
          ? const {}
          : {'isActive': _truth(current, 'isActive')},
    );
    if (values == null) return;
    final body = _MealTypeRequest(
      displayName: values['displayName']!.trim(),
      sortOrder: int.tryParse(values['sortOrder'] ?? '') ?? 0,
      isActive: values['isActive'] == 'true',
    ).toJson(create: current == null);
    await _run(
      () async => current == null
          ? _post('meal-types', body)
          : _put('meal-types/${_value(current, 'id')}', body),
      success: current == null ? 'Meal type created.' : 'Meal type updated.',
      reloadWorkspace: true,
    );
  }

  Future<void> _editMember([Map<String, dynamic>? member]) async {
    final values = await _showFields(
      title: member == null ? 'Add member' : 'Edit member',
      fields: [
        _Input(
          'firstName',
          'First name',
          _value(member, 'firstName') ?? '',
          required: true,
        ),
        _Input(
          'lastName',
          'Last name',
          _value(member, 'lastName') ?? '',
          required: true,
        ),
        _Input('externalId', 'External ID', _value(member, 'externalId') ?? ''),
        _Input('email', 'Email', _value(member, 'email') ?? '', email: true),
        _Input('phone', 'Phone', _value(member, 'phone') ?? ''),
        _Input('department', 'Department', _value(member, 'department') ?? ''),
        _Input(
          'shiftPattern',
          'Shift pattern',
          _value(member, 'shiftPattern') ?? '',
        ),
        _Input(
          'relationship',
          'Relationship',
          _value(member, 'relationship') ?? '',
        ),
        _Input(
          'ageCategory',
          'Age category',
          _value(member, 'ageCategory') ?? '',
        ),
        _Input(
          'personalAllowanceAmount',
          'Personal allowance (optional)',
          _value(member, 'personalAllowanceAmount') ?? '',
          numeric: true,
          minimum: 0,
        ),
        _Input(
          'personalAllowancePeriod',
          'Allowance period (optional)',
          _value(member, 'personalAllowancePeriod') ?? '',
        ),
      ],
      switches: member == null
          ? const {}
          : {'isActive': _truth(member, 'isActive')},
    );
    if (values == null || _entityId == null) return;
    final body = _MemberRequest.fromFields(
      values,
      update: member != null,
    ).toJson();
    await _run(
      () async => member == null
          ? _post('entities/$_entityId/members', body)
          : _put('entities/$_entityId/members/${_value(member, 'id')}', body),
      success: member == null ? 'Member created.' : 'Member updated.',
    );
  }

  Future<void> _editPreferences(Map<String, dynamic> member) async {
    final preferenceValue = member['preferences'];
    final preferences = preferenceValue is Map
        ? Map<String, dynamic>.from(preferenceValue)
        : <String, dynamic>{};
    final values = await _showFields(
      title: 'Dietary preferences',
      fields: [
        _Input(
          'saltLevel',
          'Salt level',
          _value(preferences, 'saltLevel') ?? 'NORMAL',
        ),
        _Input(
          'pepperLevel',
          'Pepper level',
          _value(preferences, 'pepperLevel') ?? 'NORMAL',
        ),
        _Input(
          'allergies',
          'Allergies',
          _value(preferences, 'allergies') ?? '',
        ),
        _Input('notes', 'Notes', _value(preferences, 'notes') ?? ''),
      ],
      switches: {
        'isVegetarian': _truth(preferences, 'isVegetarian'),
        'isVegan': _truth(preferences, 'isVegan'),
        'isHalal': _truth(preferences, 'isHalal'),
        'noOnions': _truth(preferences, 'noOnions'),
        'noGarlic': _truth(preferences, 'noGarlic'),
        'noDairy': _truth(preferences, 'noDairy'),
        'noGluten': _truth(preferences, 'noGluten'),
        'noNuts': _truth(preferences, 'noNuts'),
        'extraPortion': _truth(preferences, 'extraPortion'),
      },
    );
    if (values == null) return;
    await _run(
      () async => _put(
        'entities/$_entityId/members/${_value(member, 'id')}/preferences',
        _PreferencesRequest.fromFields(values).toJson(),
      ),
      success: 'Member preferences updated.',
    );
  }

  Future<void> _bulkImport() async {
    final rows = TextEditingController();
    final result = await showDialog<List<_BulkMemberRequest>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bulk import members'),
        content: SizedBox(
          width: MobileLayout.dialogMaxWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Enter one member per line: first name, last name, external ID, email, phone, department, shift pattern.',
              ),
              const SizedBox(height: MobileSpacing.sm),
              TextField(
                controller: rows,
                minLines: 5,
                maxLines: 10,
                decoration: const InputDecoration(
                  labelText: 'Comma-separated member rows',
                  border: OutlineInputBorder(),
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
            onPressed: () {
              final members = <_BulkMemberRequest>[];
              for (final line in rows.text.split(RegExp(r'\r?\n'))) {
                if (line.trim().isEmpty) continue;
                final columns = line
                    .split(',')
                    .map((value) => value.trim())
                    .toList();
                if (columns.length < 2 ||
                    columns[0].isEmpty ||
                    columns[1].isEmpty) {
                  _notify(
                    'Each import row needs a first and last name.',
                    isError: true,
                  );
                  return;
                }
                String? value(int index) =>
                    index < columns.length && columns[index].isNotEmpty
                    ? columns[index]
                    : null;
                members.add(
                  _BulkMemberRequest(
                    firstName: columns[0],
                    lastName: columns[1],
                    externalId: value(2),
                    email: value(3),
                    phone: value(4),
                    department: value(5),
                    shiftPattern: value(6),
                  ),
                );
              }
              Navigator.pop(context, members);
            },
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty || _entityId == null) return;
    await _run(
      () async => _client.postJsonList(
        'meal-booking/entities/$_entityId/members/bulk-import',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: result.map((member) => member.toJson()).toList(),
      ),
      success: '${result.length} members imported.',
    );
  }

  Future<void> _createAdminLink() async {
    final values = await _showFields(
      title: 'Create admin access link',
      fields: [
        _Input(
          'adminName',
          'Admin name',
          _value(_selectedEntity, 'adminName') ?? '',
        ),
        _Input(
          'adminEmail',
          'Admin email',
          _value(_selectedEntity, 'adminEmail') ?? '',
          email: true,
        ),
        _Input(
          'adminPhone',
          'Admin phone',
          _value(_selectedEntity, 'adminPhone') ?? '',
        ),
        _Input(
          'contactAddress',
          'Contact address',
          _value(_selectedEntity, 'contactAddress') ?? '',
        ),
      ],
    );
    if (values == null || _entityId == null) return;
    await _run(() async {
      final response = await _post(
        'entities/$_entityId/admin-access-links',
        _AdminAccessLinkRequest.fromFields(values).toJson(),
      );
      if (response is Map && response['token'] != null && mounted) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Admin link created'),
            content: SelectableText(
              '${response['token']}\nExpires ${response['expiresAt'] ?? '—'}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      }
    }, success: 'Admin access link created.');
  }

  Future<void> _reviewProposal(
    Map<String, dynamic> proposal, {
    required bool approve,
  }) async {
    final note = TextEditingController();
    final result = await showDialog<String?>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(approve ? 'Approve proposal?' : 'Decline proposal?'),
        content: TextField(
          controller: note,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Review note (optional)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, note.text.trim()),
            child: Text(approve ? 'Approve' : 'Decline'),
          ),
        ],
      ),
    );
    if (result == null || _entityId == null) return;
    await _run(
      () async => _post(
        'entities/$_entityId/contract-proposals/${_value(proposal, 'id')}/review',
        _ProposalReviewRequest(
          approve: approve,
          note: result.isEmpty ? null : result,
        ).toJson(),
      ),
      success: approve ? 'Proposal approved.' : 'Proposal declined.',
    );
  }

  Future<void> _generateInvoice() async {
    final values = await _showFields(
      title: 'Generate invoice',
      fields: [
        _Input('periodFrom', 'Period from', '', dateOnly: true, required: true),
        _Input(
          'periodTo',
          'Period to',
          '',
          dateOnly: true,
          required: true,
          notBefore: 'periodFrom',
          notBeforeLabel: 'Period from',
        ),
        _Input(
          'dueDate',
          'Due date',
          '',
          dateOnly: true,
          required: true,
          notBefore: 'periodTo',
          notBeforeLabel: 'Period to',
        ),
      ],
    );
    if (values == null || _entityId == null) return;
    await _run(
      () async => _post(
        'entities/$_entityId/invoices/generate',
        _GenerateInvoiceRequest.fromFields(values).toJson(),
      ),
      success: 'Invoice generated.',
    );
  }

  Future<void> _markInvoicePaid(Map<String, dynamic> invoice) async {
    final values = await _showFields(
      title: 'Mark invoice paid',
      fields: const [
        _Input('paymentReference', 'Payment reference', '', required: true),
      ],
    );
    if (values == null || _entityId == null) return;
    await _run(
      () async => _post(
        'entities/$_entityId/invoices/${_value(invoice, 'id')}/mark-paid',
        _PaymentReferenceRequest(values['paymentReference'] ?? '').toJson(),
      ),
      success: 'Invoice marked paid.',
    );
  }

  Future<void> _createTopUp() async {
    final entityId = _entityId;
    final methods = _topUpMethods;
    if (entityId == null || methods.isEmpty) return;
    final request = await showDialog<_TopUpRequest>(
      context: context,
      builder: (context) => _TopUpDialog(
        methods: methods,
        requireEmail:
            _value(_paymentOptions, 'provider')?.toLowerCase() == 'paystack',
        requireCardholderName:
            _value(_paymentOptions, 'provider')?.toLowerCase() == 'eganow',
      ),
    );
    if (request == null) return;
    Map<String, dynamic>? response;
    await _run(() async {
      final result = await _post(
        'entities/$entityId/top-ups',
        request.toJson(),
      );
      if (result is! Map) {
        throw const ApiFailure('The top-up response was invalid.');
      }
      response = Map<String, dynamic>.from(result);
      if (mounted) setState(() => _lastTopUp = response);
    }, success: 'Top-up request submitted.');
    if (response != null) await _openTopUpCheckout(response!);
  }

  Future<void> _openTopUpCheckout(Map<String, dynamic> response) async {
    final checkoutLink = _value(response, 'clientSecret');
    final redirect = _value(response, 'redirectHtml');
    final uri =
        _secureCheckoutUri(checkoutLink) ?? _secureCheckoutUri(redirect);
    if (uri == null) {
      if (checkoutLink != null || redirect != null) {
        _notify(
          'The payment provider returned a checkout step that this app cannot open. Contact your tenant administrator for help.',
          isError: true,
        );
      }
      return;
    }
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        _notify(
          'Could not open the secure payment page. Return to the top-up and refresh its status after completing payment.',
          isError: true,
        );
      }
    } on PlatformException {
      if (mounted) {
        _notify(
          'Could not open the secure payment page. Return to the top-up and refresh its status after completing payment.',
          isError: true,
        );
      }
    }
  }

  Future<void> _refreshTopUp() async {
    final id = _value(_lastTopUp, 'id');
    if (_entityId == null || id == null) return;
    await _run(() async {
      final response = await _post(
        'entities/$_entityId/top-ups/$id/refresh',
        {},
      );
      if (response is Map && mounted) {
        setState(() => _lastTopUp = Map<String, dynamic>.from(response));
      }
    }, success: 'Top-up status refreshed.');
  }

  Future<void> _chooseKitchenDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _kitchenDate,
      firstDate: MobileDateBounds.earliest(),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (date != null && mounted) setState(() => _kitchenDate = date);
  }

  Future<Map<String, String>?> _showFields({
    required String title,
    required List<_Input> fields,
    Map<String, bool> switches = const {},
  }) async {
    final switchValues = Map<String, bool>.from(switches);
    final controllers = {
      for (final field in fields)
        field.key: TextEditingController(text: field.initial),
    };
    final selections = <String, String?>{
      for (final field in fields)
        if (field.options != null && !field.multipleOptions)
          field.key: _matchingOptionKey(field.options!, field.initial),
    };
    final selectedOptions = <String, Set<String>>{
      for (final field in fields)
        if (field.options != null && field.multipleOptions)
          field.key: field.initial
              .split(',')
              .map((value) => value.trim().toUpperCase())
              .where(field.options!.containsKey)
              .toSet(),
    };
    final formKey = GlobalKey<FormState>();
    final values = <String, String>{};
    void captureValues() {
      for (final field in fields) {
        if (field.options != null && field.multipleOptions) {
          values[field.key] = field.options!.keys
              .where(selectedOptions[field.key]!.contains)
              .join(',');
        } else if (field.options != null) {
          values[field.key] = selections[field.key] ?? '';
        } else {
          values[field.key] = controllers[field.key]!.text.trim();
        }
      }
      for (final entry in switchValues.entries) {
        values[entry.key] = '${entry.value}';
      }
    }

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => _FormControllerOwner(
        controllers: controllers,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: MobileLayout.dialogMaxWidth,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final field in fields)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: MobileSpacing.sm,
                          ),
                          child: _formField(
                            field,
                            controllers,
                            selections,
                            selectedOptions,
                            setDialogState,
                          ),
                        ),
                      for (final entry in switchValues.entries)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(_humanize(entry.key)),
                          value: entry.value,
                          onChanged: (value) {
                            switchValues[entry.key] = value;
                            setDialogState(() {});
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (formKey.currentState!.validate()) {
                    captureValues();
                    Navigator.pop(context, true);
                  }
                },
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
    return result == true ? values : null;
  }

  Widget _formField(
    _Input field,
    Map<String, TextEditingController> controllers,
    Map<String, String?> selections,
    Map<String, Set<String>> selectedOptions,
    StateSetter setDialogState,
  ) {
    final controller = controllers[field.key]!;
    if (field.options != null && field.multipleOptions) {
      return FormField<Set<String>>(
        key: ValueKey('meal-field-${field.key}'),
        initialValue: selectedOptions[field.key],
        validator: (value) => field.required && (value?.isEmpty ?? true)
            ? 'Select at least one day.'
            : null,
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(field.label, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: MobileSpacing.xs),
            Wrap(
              spacing: MobileSpacing.xs,
              runSpacing: MobileSpacing.xxs,
              children: field.options!.entries.map((option) {
                final selected = selectedOptions[field.key]!.contains(
                  option.key,
                );
                return FilterChip(
                  key: ValueKey('meal-option-${field.key}-${option.key}'),
                  label: Text(option.value),
                  selected: selected,
                  onSelected: (enabled) {
                    if (enabled) {
                      selectedOptions[field.key]!.add(option.key);
                    } else {
                      selectedOptions[field.key]!.remove(option.key);
                    }
                    state.didChange(Set.of(selectedOptions[field.key]!));
                    setDialogState(() {});
                  },
                );
              }).toList(),
            ),
            if (state.errorText != null)
              Padding(
                padding: const EdgeInsets.only(
                  top: MobileSpacing.xxs,
                  left: MobileSpacing.sm,
                ),
                child: Text(
                  state.errorText!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      );
    }
    if (field.options != null) {
      return DropdownButtonFormField<String>(
        key: ValueKey('meal-field-${field.key}'),
        initialValue: selections[field.key],
        decoration: InputDecoration(
          labelText: field.label,
          helperText: field.helperText,
        ),
        items: field.options!.entries
            .map(
              (option) => DropdownMenuItem(
                value: option.key,
                child: Text(option.value),
              ),
            )
            .toList(),
        validator: (value) => field.required && value == null
            ? 'Choose ${field.label.toLowerCase()}.'
            : null,
        onChanged: (value) {
          selections[field.key] = value;
          if (value != null) controller.text = value;
          setDialogState(() {});
        },
      );
    }
    return TextFormField(
      key: ValueKey('meal-field-${field.key}'),
      controller: controller,
      readOnly: field.dateOnly,
      keyboardType: field.numeric
          ? TextInputType.numberWithOptions(decimal: !field.wholeNumber)
          : field.email
          ? TextInputType.emailAddress
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: field.label,
        helperText: field.helperText,
        suffixIcon: field.dateOnly
            ? const Icon(Icons.calendar_today_outlined)
            : null,
      ),
      onTap: field.dateOnly
          ? () async {
              final initialDate = _dateOnly(controller.text) ?? DateTime.now();
              final selectedDate = await showDatePicker(
                context: context,
                initialDate: initialDate,
                firstDate: MobileDateBounds.earliest(),
                lastDate: DateTime.now().add(const Duration(days: 3650)),
              );
              if (selectedDate != null) {
                controller.text = _date(selectedDate);
                setDialogState(() {});
              }
            }
          : null,
      validator: (value) =>
          _validateInput(field, value, controllers, selections),
    );
  }

  String? _validateInput(
    _Input field,
    String? value,
    Map<String, TextEditingController> controllers,
    Map<String, String?> selections,
  ) {
    final text = value?.trim() ?? '';
    final postpaidCreditLimit =
        field.key == 'creditLimit' && selections['billingMode'] == 'POSTPAID';
    if ((field.required || postpaidCreditLimit) && text.isEmpty) {
      return postpaidCreditLimit
          ? 'Enter a credit limit for postpaid plans.'
          : '${field.label} is required.';
    }
    if (text.isEmpty) return null;
    if (field.key == 'currency' && !RegExp(r'^[A-Za-z]{3}$').hasMatch(text)) {
      return 'Enter a three-letter ISO currency code.';
    }
    if (field.dateOnly) {
      final date = _dateOnly(text);
      if (date == null) return 'Choose a valid date.';
      final earlierDate = field.notBefore == null
          ? null
          : _dateOnly(controllers[field.notBefore]?.text);
      if (earlierDate != null && date.isBefore(earlierDate)) {
        return '${field.label} must be on or after ${field.notBeforeLabel ?? 'the selected date'}.';
      }
    }
    if (field.email && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text)) {
      return 'Enter a valid email address.';
    }
    if (field.numeric) {
      final number = double.tryParse(text);
      if (number == null || !number.isFinite) return 'Enter a valid number.';
      if (field.wholeNumber && number.truncateToDouble() != number) {
        return 'Enter a whole number.';
      }
      if (field.minimum != null && number < field.minimum!) {
        return 'Must be at least ${field.minimum}.';
      }
      if (field.maximum != null && number > field.maximum!) {
        return 'Must be no more than ${field.maximum}.';
      }
      if (field.key == 'creditLimit' &&
          selections['billingMode'] == 'POSTPAID' &&
          number <= 0) {
        return 'Postpaid plans need a positive credit limit.';
      }
    }
    return null;
  }

  String _firstMenuName(Map<String, dynamic>? schedule) {
    final items = schedule?['menuItems'];
    return items is List && items.isNotEmpty && items.first is Map
        ? _value(Map<String, dynamic>.from(items.first as Map), 'name') ?? ''
        : '';
  }

  String _firstMenuPrice(Map<String, dynamic>? schedule) {
    final items = schedule?['menuItems'];
    return items is List && items.isNotEmpty && items.first is Map
        ? _value(Map<String, dynamic>.from(items.first as Map), 'price') ?? ''
        : '';
  }

  bool _adminLinkActive(Map<String, dynamic> link) {
    if (_value(link, 'revokedAt') != null) return false;
    final expires = DateTime.tryParse(_value(link, 'expiresAt') ?? '');
    return expires != null && expires.isAfter(DateTime.now());
  }
}

class _FormControllerOwner extends StatefulWidget {
  const _FormControllerOwner({required this.controllers, required this.child});

  final Map<String, TextEditingController> controllers;
  final Widget child;

  @override
  State<_FormControllerOwner> createState() => _FormControllerOwnerState();
}

class _FormControllerOwnerState extends State<_FormControllerOwner> {
  @override
  void dispose() {
    for (final controller in widget.controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _Input {
  const _Input(
    this.key,
    this.label,
    this.initial, {
    this.numeric = false,
    this.wholeNumber = false,
    this.required = false,
    this.dateOnly = false,
    this.email = false,
    this.multipleOptions = false,
    this.options,
    this.helperText,
    this.minimum,
    this.maximum,
    this.notBefore,
    this.notBeforeLabel,
  });

  final String key;
  final String label;
  final String initial;
  final bool numeric;
  final bool wholeNumber;
  final bool required;
  final bool dateOnly;
  final bool email;
  final bool multipleOptions;
  final Map<String, String>? options;
  final String? helperText;
  final double? minimum, maximum;
  final String? notBefore, notBeforeLabel;
}

class _MealPlanRequest {
  const _MealPlanRequest({
    required this.name,
    required this.description,
    required this.entityType,
    required this.billingMode,
    required this.creditLimit,
    required this.currency,
    required this.allowanceAmount,
    required this.allowancePeriod,
    required this.allowExcessCopay,
    required this.cutoffHoursBefore,
    required this.mealTimesPerWeek,
    required this.mealTimesPerMonth,
    required this.activeDays,
    required this.isActive,
  });

  final String name, entityType, billingMode, currency, activeDays;
  final String? description, allowancePeriod;
  final double creditLimit, allowanceAmount;
  final bool allowExcessCopay, isActive;
  final int cutoffHoursBefore;
  final int? mealTimesPerWeek, mealTimesPerMonth;

  factory _MealPlanRequest.fromFields(
    Map<String, String> fields, {
    required bool active,
  }) => _MealPlanRequest(
    name: fields['name']!,
    description: _nullable(fields['description']),
    entityType: fields['entityType']!,
    billingMode: fields['billingMode']!,
    creditLimit: double.tryParse(fields['creditLimit'] ?? '') ?? 0,
    currency: fields['currency']!.toUpperCase(),
    allowanceAmount: double.tryParse(fields['allowanceAmount'] ?? '') ?? 0,
    allowancePeriod: _nullable(fields['allowancePeriod']),
    allowExcessCopay: fields['allowExcessCopay'] == 'true',
    cutoffHoursBefore: int.parse(fields['cutoffHoursBefore']!),
    mealTimesPerWeek: int.tryParse(fields['mealTimesPerWeek'] ?? ''),
    mealTimesPerMonth: int.tryParse(fields['mealTimesPerMonth'] ?? ''),
    activeDays: fields['activeDays']!,
    isActive: active,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'description': description,
    'entityType': entityType,
    'billingMode': billingMode,
    'creditLimit': creditLimit,
    'currency': currency,
    'allowanceAmount': allowanceAmount,
    'allowancePeriod': allowancePeriod,
    'allowExcessCopay': allowExcessCopay,
    'cutoffHoursBefore': cutoffHoursBefore,
    'mealTimesPerWeek': mealTimesPerWeek,
    'mealTimesPerMonth': mealTimesPerMonth,
    'activeDays': activeDays,
    'isActive': isActive,
  };
}

class _ScheduleRequest {
  const _ScheduleRequest(this.fields, {required this.update});

  final Map<String, String> fields;
  final bool update;

  factory _ScheduleRequest.fromFields(
    Map<String, String> fields, {
    required bool update,
  }) => _ScheduleRequest(fields, update: update);

  Map<String, dynamic> toJson() {
    final name = fields['name']!;
    final from = fields['validFrom']!;
    final to = fields['validTo']!;
    final menuName = _nullable(fields['menuItemName']);
    final menuPrice = double.tryParse(fields['menuItemPrice'] ?? '');
    final menuItems = menuName == null
        ? <Map<String, dynamic>>[]
        : [
            {
              'name': menuName,
              'price': menuPrice ?? 0,
              'description': null,
              'menuItemId': null,
            },
          ];
    if (update) {
      return {
        'name': name,
        'validFrom': from,
        'validTo': to,
        'activeDays': _nullable(fields['activeDays']),
        'mealType': _nullable(fields['mealType']),
        'shiftPattern': _nullable(fields['shiftPattern']),
        'menuItems': menuItems,
        'status': null,
      };
    }
    return {
      'name': name,
      'validFrom': from,
      'validTo': to,
      'activeDays': _nullable(fields['activeDays']),
      'mealType': fields['mealType']!,
      'shiftPattern': _nullable(fields['shiftPattern']),
      'menuItems': menuItems,
    };
  }
}

class _MealTypeRequest {
  const _MealTypeRequest({
    required this.displayName,
    required this.sortOrder,
    required this.isActive,
  });

  final String displayName;
  final int sortOrder;
  final bool isActive;

  Map<String, dynamic> toJson({required bool create}) => {
    'displayName': displayName,
    'sortOrder': sortOrder,
    if (!create) 'isActive': isActive,
  };
}

class _MemberRequest {
  const _MemberRequest(this.fields, {required this.update});

  final Map<String, String> fields;
  final bool update;

  factory _MemberRequest.fromFields(
    Map<String, String> fields, {
    required bool update,
  }) => _MemberRequest(fields, update: update);

  Map<String, dynamic> toJson() => {
    'firstName': _nullable(fields['firstName']),
    'lastName': _nullable(fields['lastName']),
    'externalId': _nullable(fields['externalId']),
    'email': _nullable(fields['email']),
    'phone': _nullable(fields['phone']),
    'department': _nullable(fields['department']),
    'shiftPattern': _nullable(fields['shiftPattern']),
    'relationship': _nullable(fields['relationship']),
    'ageCategory': _nullable(fields['ageCategory']),
    if (update) 'isActive': fields['isActive'] == 'true',
    'personalAllowanceAmount': double.tryParse(
      fields['personalAllowanceAmount'] ?? '',
    ),
    'personalAllowancePeriod': _nullable(fields['personalAllowancePeriod']),
  };
}

class _PreferencesRequest {
  const _PreferencesRequest(this.fields);

  final Map<String, String> fields;

  factory _PreferencesRequest.fromFields(Map<String, String> fields) =>
      _PreferencesRequest(fields);

  Map<String, dynamic> toJson() => {
    for (final key in [
      'isVegetarian',
      'isVegan',
      'isHalal',
      'noOnions',
      'noGarlic',
      'noDairy',
      'noGluten',
      'noNuts',
      'extraPortion',
    ])
      key: fields[key] == 'true',
    'saltLevel': _nullable(fields['saltLevel']),
    'pepperLevel': _nullable(fields['pepperLevel']),
    'allergies': _nullable(fields['allergies']),
    'notes': _nullable(fields['notes']),
  };
}

class _BulkMemberRequest {
  const _BulkMemberRequest({
    required this.firstName,
    required this.lastName,
    this.externalId,
    this.email,
    this.phone,
    this.department,
    this.shiftPattern,
  });

  final String firstName, lastName;
  final String? externalId, email, phone, department, shiftPattern;

  Map<String, dynamic> toJson() => {
    'firstName': firstName,
    'lastName': lastName,
    'externalId': externalId,
    'email': email,
    'phone': phone,
    'department': department,
    'shiftPattern': shiftPattern,
  };
}

class _AdminAccessLinkRequest {
  const _AdminAccessLinkRequest(this.fields);

  final Map<String, String> fields;

  factory _AdminAccessLinkRequest.fromFields(Map<String, String> fields) =>
      _AdminAccessLinkRequest(fields);

  Map<String, dynamic> toJson() => {
    'adminName': _nullable(fields['adminName']),
    'adminEmail': _nullable(fields['adminEmail']),
    'adminPhone': _nullable(fields['adminPhone']),
    'contactAddress': _nullable(fields['contactAddress']),
  };
}

class _ProposalReviewRequest {
  const _ProposalReviewRequest({required this.approve, this.note});

  final bool approve;
  final String? note;

  Map<String, dynamic> toJson() => {'approve': approve, 'note': note};
}

class _GenerateInvoiceRequest {
  const _GenerateInvoiceRequest(this.fields);

  final Map<String, String> fields;

  factory _GenerateInvoiceRequest.fromFields(Map<String, String> fields) =>
      _GenerateInvoiceRequest(fields);

  Map<String, dynamic> toJson() => {
    'periodFrom': fields['periodFrom']!,
    'periodTo': fields['periodTo']!,
    'dueDate': fields['dueDate']!,
  };
}

class _PaymentReferenceRequest {
  const _PaymentReferenceRequest(this.paymentReference);

  final String paymentReference;

  Map<String, dynamic> toJson() => {'paymentReference': paymentReference};
}

class _TopUpRequest {
  const _TopUpRequest({
    required this.amount,
    required this.method,
    required this.accountNumber,
    required this.accountName,
    required this.email,
    required this.narration,
    required this.expiryDateMonth,
    required this.expiryDateYear,
    required this.cvv,
  });

  final double amount;
  final _TopUpMethod method;
  final String accountNumber;
  final String? accountName;
  final String? email;
  final String? narration;
  final int expiryDateMonth;
  final int expiryDateYear;
  final String? cvv;

  Map<String, dynamic> toJson() => {
    'amount': amount,
    'collectionDetails': {
      'partnerCode': method.partnerCode,
      'accountNumber': accountNumber,
      'accountName': accountName,
      'email': email,
      'narration': narration,
      'expiryDateMonth': expiryDateMonth,
      'expiryDateYear': expiryDateYear,
      'cvv': cvv,
      'channel': method.accountType == 'card' ? 'card' : 'mobile_money',
    },
  };
}

class _TopUpMethod {
  const _TopUpMethod({
    required this.partnerCode,
    required this.accountType,
    required this.label,
    this.hostedCheckout = false,
  });

  final String partnerCode;
  final String accountType;
  final String label;
  final bool hostedCheckout;
}

class _CollectionOptionsLoad {
  const _CollectionOptionsLoad(this.options, this.error);

  final Map<String, dynamic>? options;
  final String? error;
}

class _TopUpDialog extends StatefulWidget {
  const _TopUpDialog({
    required this.methods,
    required this.requireEmail,
    required this.requireCardholderName,
  });

  final List<_TopUpMethod> methods;
  final bool requireEmail;
  final bool requireCardholderName;

  @override
  State<_TopUpDialog> createState() => _TopUpDialogState();
}

class _TopUpDialogState extends State<_TopUpDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _accountNumber = TextEditingController();
  final _accountName = TextEditingController();
  final _email = TextEditingController();
  final _narration = TextEditingController();
  final _expiryMonth = TextEditingController();
  final _expiryYear = TextEditingController();
  final _cvv = TextEditingController();
  late _TopUpMethod? _method = widget.methods.length == 1
      ? widget.methods.single
      : null;

  bool get _isCard => _method?.accountType == 'card';
  bool get _isHostedCheckout => _method?.hostedCheckout == true;

  @override
  void dispose() {
    _amount.dispose();
    _accountNumber.dispose();
    _accountName.dispose();
    _email.dispose();
    _narration.dispose();
    _expiryMonth.dispose();
    _expiryYear.dispose();
    _cvv.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final method = _method;
    if (method == null) return;
    final amount = double.parse(_amount.text.trim());
    final hostedCheckout = method.hostedCheckout;
    Navigator.of(context).pop(
      _TopUpRequest(
        amount: amount,
        method: method,
        accountNumber: hostedCheckout
            ? ''
            : _isCard
            ? _accountNumber.text.replaceAll(RegExp(r'\D'), '')
            : _accountNumber.text.trim(),
        accountName: _nullable(_accountName.text),
        email: _nullable(_email.text),
        narration: _nullable(_narration.text),
        expiryDateMonth: _isCard && !hostedCheckout
            ? int.parse(_expiryMonth.text.trim())
            : 0,
        expiryDateYear: _isCard && !hostedCheckout
            ? int.parse(_expiryYear.text.trim())
            : 0,
        cvv: _isCard && !hostedCheckout ? _cvv.text.trim() : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Top up meal credits'),
    content: SizedBox(
      width: MobileLayout.dialogMaxWidth,
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const ValueKey('top-up-amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Amount',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final raw = value?.trim() ?? '';
                  if (!RegExp(r'^\d+(?:\.\d{1,4})?$').hasMatch(raw)) {
                    return 'Enter a positive amount with up to 4 decimal places.';
                  }
                  if ((double.tryParse(raw) ?? 0) <= 0) {
                    return 'Amount must be greater than zero.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: MobileSpacing.sm),
              DropdownButtonFormField<_TopUpMethod>(
                initialValue: _method,
                decoration: const InputDecoration(
                  labelText: 'Payment method',
                  border: OutlineInputBorder(),
                ),
                items: widget.methods
                    .map(
                      (method) => DropdownMenuItem(
                        value: method,
                        child: Text(method.label),
                      ),
                    )
                    .toList(),
                onChanged: (method) {
                  setState(() => _method = method);
                },
                validator: (method) =>
                    method == null ? 'Choose a payment method.' : null,
              ),
              if (_isHostedCheckout) ...[
                const SizedBox(height: MobileSpacing.xs),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'You will complete payment on the provider’s secure checkout.',
                  ),
                ),
              ],
              const SizedBox(height: MobileSpacing.sm),
              if (_method != null && _isCard && !_isHostedCheckout)
                _field(
                  key: const ValueKey('top-up-account-number'),
                  controller: _accountNumber,
                  label: 'Card number',
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    final digits = (value ?? '').replaceAll(RegExp(r'\D'), '');
                    return digits.length < 12 || digits.length > 19
                        ? 'Enter a valid card number.'
                        : null;
                  },
                )
              else if (_method != null && !_isCard)
                _field(
                  key: const ValueKey('top-up-account-number'),
                  controller: _accountNumber,
                  label: 'Mobile-money phone number',
                  keyboardType: TextInputType.phone,
                  validator: (value) => (value?.trim().isEmpty ?? true)
                      ? 'Enter the payer’s phone number.'
                      : null,
                ),
              if (_method != null && _isCard && !_isHostedCheckout) ...[
                const SizedBox(height: MobileSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        controller: _expiryMonth,
                        label: 'Expiry month',
                        keyboardType: TextInputType.number,
                        validator: (value) {
                          final month = int.tryParse(value ?? '');
                          return month == null || month < 1 || month > 12
                              ? 'Use 1–12.'
                              : null;
                        },
                      ),
                    ),
                    const SizedBox(width: MobileSpacing.sm),
                    Expanded(
                      child: _field(
                        controller: _expiryYear,
                        label: 'Expiry year (YY)',
                        keyboardType: TextInputType.number,
                        validator: (value) {
                          final year = int.tryParse(value ?? '');
                          return year == null || year < 0 || year > 99
                              ? 'Enter a two-digit year.'
                              : null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: MobileSpacing.sm),
                _field(
                  controller: _cvv,
                  label: 'CVV',
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  validator: (value) =>
                      RegExp(r'^\d{3,4}$').hasMatch(value ?? '')
                      ? null
                      : 'Enter a 3- or 4-digit CVV.',
                ),
              ],
              const SizedBox(height: MobileSpacing.sm),
              _field(
                controller: _accountName,
                label: _isCard && widget.requireCardholderName
                    ? 'Cardholder name'
                    : 'Account name (optional)',
                validator: _isCard && widget.requireCardholderName
                    ? (value) => (value?.trim().isEmpty ?? true)
                          ? 'Enter the cardholder name.'
                          : null
                    : null,
              ),
              const SizedBox(height: MobileSpacing.sm),
              _field(
                key: const ValueKey('top-up-email'),
                controller: _email,
                label: widget.requireEmail ? 'Email' : 'Email (optional)',
                keyboardType: TextInputType.emailAddress,
                validator: (value) {
                  final email = value?.trim() ?? '';
                  if (widget.requireEmail && email.isEmpty) {
                    return 'Enter an email address for this payment provider.';
                  }
                  if (email.isNotEmpty &&
                      !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
                    return 'Enter a valid email address.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: MobileSpacing.sm),
              _field(controller: _narration, label: 'Payment note (optional)'),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Start top-up')),
    ],
  );

  Widget _field({
    Key? key,
    required TextEditingController controller,
    required String label,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
    bool obscureText = false,
  }) => TextFormField(
    key: key,
    controller: controller,
    keyboardType: keyboardType,
    obscureText: obscureText,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    validator: validator,
  );
}

String? _value(Map<String, dynamic>? map, String key) {
  final value = map?[key];
  if (value == null) return null;
  return value.toString();
}

bool _truth(Map<String, dynamic>? map, String key) =>
    map?[key] == true || map?[key]?.toString().toLowerCase() == 'true';

String? _nullable(String? value) =>
    value == null || value.trim().isEmpty ? null : value.trim();

String? _matchingOptionKey(Map<String, String> options, String value) {
  for (final option in options.keys) {
    if (option.toLowerCase() == value.trim().toLowerCase()) return option;
  }
  return null;
}

Uri? _secureCheckoutUri(String? value) {
  if (value == null) return null;
  final uri = Uri.tryParse(value.trim());
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
      ? uri
      : null;
}

String _date(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

DateTime? _dateOnly(String? value) {
  if (value == null) return null;
  final date = DateTime.tryParse(value);
  return date == null ? null : DateTime(date.year, date.month, date.day);
}

String _humanize(String text) => text
    .replaceAllMapped(RegExp(r'[A-Z]?[a-z]+|[A-Z]+'), (match) {
      final word = match.group(0)!;
      return '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}';
    })
    .replaceAll(RegExp(r'([a-z])([A-Z])'), r'$1 $2');

String _safeError(Object error) {
  if (error is ApiFailure) return error.message;
  return 'The request could not be completed. Check your connection and try again.';
}
