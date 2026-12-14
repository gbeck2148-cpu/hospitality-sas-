import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class MealBookingScreen extends StatefulWidget {
  const MealBookingScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<MealBookingScreen> createState() => _MealBookingScreenState();
}

class _MealBookingScreenState extends State<MealBookingScreen> {
  static const _days = [
    'MONDAY',
    'TUESDAY',
    'WEDNESDAY',
    'THURSDAY',
    'FRIDAY',
    'SATURDAY',
    'SUNDAY',
  ];

  List<Map<String, dynamic>> _entities = [];
  List<Map<String, dynamic>> _orders = [];
  Map<String, dynamic>? _selectedEntity;
  Map<String, dynamic>? _dashboard;
  DateTime _ordersDate = DateTime.now();
  bool _loadingEntities = true;
  bool _loadingOrders = true;
  bool _loadingDashboard = false;
  String? _entitiesError;
  String? _ordersError;
  String? _dashboardError;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    await Future.wait([_loadEntities(), _loadOrders()]);
  }

  Future<void> _loadEntities({String? preferredId}) async {
    setState(() {
      _loadingEntities = true;
      _entitiesError = null;
    });
    try {
      final entities = await hospitalityApi.getRows(
        'meal-booking/entities',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (!mounted) return;
      final preferred = entities.where(
        (entity) => _text(entity, ['id']) == preferredId,
      );
      final previous = entities.where(
        (entity) => _text(entity, ['id']) == _text(_selectedEntity, ['id']),
      );
      final selected = preferred.isNotEmpty
          ? preferred.first
          : previous.isNotEmpty
          ? previous.first
          : null;
      setState(() {
        _entities = entities;
        _selectedEntity = selected;
        _loadingEntities = false;
      });
      final id = _text(selected, ['id']);
      if (id != null) {
        await _loadDashboard(id);
      } else {
        setState(() {
          _dashboard = null;
          _dashboardError = null;
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _entitiesError = error.toString();
        _loadingEntities = false;
      });
    }
  }

  Future<void> _loadDashboard(String entityId) async {
    setState(() {
      _loadingDashboard = true;
      _dashboardError = null;
    });
    try {
      final result = await hospitalityApi.getJson(
        'meal-booking/entities/$entityId/dashboard',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (result is! Map) {
        throw const ApiFailure('The contract dashboard response is invalid.');
      }
      if (!mounted) return;
      setState(() {
        _dashboard = Map<String, dynamic>.from(result);
        _loadingDashboard = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _dashboardError = error.toString();
        _loadingDashboard = false;
      });
    }
  }

  Future<void> _loadOrders() async {
    setState(() {
      _loadingOrders = true;
      _ordersError = null;
    });
    try {
      final orders = await hospitalityApi.getRows(
        'meal-booking/orders',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'date': _dateKey(_ordersDate)},
      );
      if (!mounted) return;
      setState(() {
        _orders = orders;
        _loadingOrders = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _ordersError = error.toString();
        _loadingOrders = false;
      });
    }
  }

  Future<void> _chooseOrdersDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _ordersDate,
      firstDate: MobileDateBounds.earliest(),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (date == null || !mounted) return;
    setState(() => _ordersDate = date);
    await _loadOrders();
  }

  Future<void> _createEntity() async {
    final name = TextEditingController();
    final creditLimit = TextEditingController();
    final currency = TextEditingController();
    final cutoffHours = TextEditingController();
    final collectionDays = TextEditingController();
    String? entityType;
    String? billingMode;
    final activeDays = <String>{};
    var saving = false;
    String? error;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create contract entity'),
          content: SizedBox(
            width: MobileLayout.dialogWidth(context),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: MobileSpacing.sm),
                      child: Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  TextField(
                    controller: name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Name *'),
                  ),
                  const SizedBox(height: MobileSpacing.xs),
                  DropdownButtonFormField<String>(
                    initialValue: entityType,
                    decoration: const InputDecoration(labelText: 'Entity type'),
                    items: const [
                      DropdownMenuItem(
                        value: 'CORPORATE',
                        child: Text('Corporate / institutional'),
                      ),
                      DropdownMenuItem(value: 'FAMILY', child: Text('Family')),
                      DropdownMenuItem(value: 'OTHER', child: Text('Other')),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => entityType = value);
                      }
                    },
                  ),
                  const SizedBox(height: MobileSpacing.xs),
                  DropdownButtonFormField<String>(
                    initialValue: billingMode,
                    decoration: const InputDecoration(
                      labelText: 'Billing mode',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'PREPAID',
                        child: Text('Prepaid credit'),
                      ),
                      DropdownMenuItem(
                        value: 'POSTPAID',
                        child: Text('Postpaid / invoiced'),
                      ),
                      DropdownMenuItem(
                        value: 'PAY_AS_YOU_EAT',
                        child: Text('Pay as you eat'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => billingMode = value);
                      }
                    },
                  ),
                  const SizedBox(height: MobileSpacing.xs),
                  TextField(
                    controller: creditLimit,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Credit limit',
                    ),
                  ),
                  const SizedBox(height: MobileSpacing.xs),
                  TextField(
                    controller: currency,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 3,
                    decoration: const InputDecoration(
                      labelText: 'Currency (optional)',
                      counterText: '',
                    ),
                  ),
                  if (billingMode == 'PAY_AS_YOU_EAT') ...[
                    const SizedBox(height: MobileSpacing.xs),
                    TextField(
                      controller: collectionDays,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Payment due window (days)',
                      ),
                    ),
                  ],
                  const SizedBox(height: MobileSpacing.xs),
                  TextField(
                    controller: cutoffHours,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Order cut-off (hours before meal)',
                    ),
                  ),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: MobileSpacing.fieldInset,
                        bottom: MobileSpacing.xxs,
                      ),
                      child: Text('Ordering days'),
                    ),
                  ),
                  Wrap(
                    spacing: MobileSpacing.xxs,
                    children: [
                      for (final day in _days)
                        FilterChip(
                          label: Text(day.substring(0, 3)),
                          selected: activeDays.contains(day),
                          onSelected: (selected) => setDialogState(() {
                            if (selected) {
                              activeDays.add(day);
                            } else {
                              activeDays.remove(day);
                            }
                          }),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final parsedCredit = double.tryParse(
                        creditLimit.text.trim(),
                      );
                      final parsedCutoff = int.tryParse(
                        cutoffHours.text.trim(),
                      );
                      final parsedCollection = int.tryParse(
                        collectionDays.text.trim(),
                      );
                      final selectedEntityType = entityType;
                      final selectedBillingMode = billingMode;
                      if (name.text.trim().isEmpty ||
                          activeDays.isEmpty ||
                          parsedCredit == null ||
                          parsedCredit < 0 ||
                          parsedCutoff == null ||
                          parsedCutoff < 0 ||
                          parsedCutoff > 168 ||
                          selectedEntityType == null ||
                          selectedBillingMode == null ||
                          (billingMode == 'PAY_AS_YOU_EAT' &&
                              (parsedCollection == null ||
                                  parsedCollection < 1 ||
                                  parsedCollection > 365))) {
                        setDialogState(
                          () => error =
                              'Enter a name, valid billing values, cut-off, and at least one ordering day.',
                        );
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        final result = await hospitalityApi.postJson(
                          'meal-booking/entities',
                          principal: ApiPrincipal.tenant,
                          tenant: widget.session.tenant,
                          body: {
                            'name': name.text.trim(),
                            'entityType': selectedEntityType,
                            'billingMode': selectedBillingMode,
                            'creditLimit': parsedCredit,
                            'currency': currency.text.trim().isEmpty
                                ? null
                                : currency.text.trim().toUpperCase(),
                            'cutoffHoursBefore': parsedCutoff,
                            'activeDays': _days
                                .where(activeDays.contains)
                                .join(','),
                            if (billingMode == 'PAY_AS_YOU_EAT')
                              'payAsYouEatCollectionDays': parsedCollection,
                          },
                        );
                        if (!dialogContext.mounted) return;
                        Navigator.pop(dialogContext);
                        final id = result is Map ? _text(result, ['id']) : null;
                        await _loadEntities(preferredId: id);
                        if (!mounted) return;
                        _message('Contract entity created.');
                      } catch (exception) {
                        setDialogState(() {
                          saving = false;
                          error = exception.toString();
                        });
                      }
                    },
              child: Text(saving ? 'Creating…' : 'Create entity'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    creditLimit.dispose();
    currency.dispose();
    cutoffHours.dispose();
    collectionDays.dispose();
  }

  void _message(String value) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Meal booking'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Overview'),
            Tab(text: 'Orders'),
          ],
        ),
      ),
      body: TabBarView(children: [_buildOverview(), _buildOrders()]),
    ),
  );

  Widget _buildOverview() {
    if (_loadingEntities) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_entitiesError != null) {
      return _MealBookingError(
        message: _entitiesError!,
        onRetry: _loadEntities,
      );
    }
    if (_entities.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(MobileSpacing.xl),
        children: [
          const SizedBox(height: MobileLayout.compactContentHeight),
          const Icon(Icons.restaurant_outlined, size: MobileIconSize.hero),
          const SizedBox(height: MobileSpacing.sm),
          Text(
            'No contract entities yet',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: MobileSpacing.xs),
          const Text(
            'Create an entity to manage meal plans, members, and contract orders.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: MobileSpacing.md),
          Center(
            child: FilledButton.icon(
              onPressed: _createEntity,
              icon: const Icon(Icons.add),
              label: const Text('Create entity'),
            ),
          ),
        ],
      );
    }
    final entityId = _text(_selectedEntity, ['id']);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(MobileSpacing.md),
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: entityId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Contract entity',
                  ),
                  items: [
                    for (final entity in _entities)
                      if (_text(entity, ['id']) case final id?)
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            _text(entity, ['name']) ?? 'Contract entity',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  ],
                  onChanged: (id) {
                    if (id == null) return;
                    final entity = _entities.firstWhere(
                      (item) => _text(item, ['id']) == id,
                    );
                    setState(() => _selectedEntity = entity);
                    _loadDashboard(id);
                  },
                ),
              ),
              const SizedBox(width: MobileSpacing.xs),
              IconButton.filledTonal(
                tooltip: 'Create contract entity',
                onPressed: _createEntity,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          if (_selectedEntity != null) ...[
            const SizedBox(height: MobileSpacing.sm),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(MobileSpacing.fieldInset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _text(_selectedEntity, ['name']) ?? 'Contract entity',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: MobileSpacing.xxs),
                    Text(
                      '${_text(_selectedEntity, ['entityType']) ?? 'Entity'} · '
                      '${_text(_selectedEntity, ['billingMode']) ?? 'Billing not set'} · '
                      '${_text(_selectedEntity, ['status']) ?? 'Unknown status'}',
                    ),
                    const SizedBox(height: MobileSpacing.xxs),
                    Text(
                      'Credit balance: ${_money(_selectedEntity?['creditBalance'], _selectedEntity?['currency'])}'
                      '${_selectedEntity?['creditLimit'] == null ? '' : ' / ${_money(_selectedEntity?['creditLimit'], _selectedEntity?['currency'])} limit'}',
                    ),
                    if (_text(_selectedEntity, ['adminName', 'adminEmail']) !=
                        null)
                      Padding(
                        padding: const EdgeInsets.only(top: MobileSpacing.xxs),
                        child: Text(
                          [
                            _text(_selectedEntity, ['adminName']),
                            _text(_selectedEntity, ['adminEmail']),
                            _text(_selectedEntity, ['adminPhone']),
                          ].whereType<String>().join(' · '),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: MobileSpacing.buttonVertical),
          if (_loadingDashboard)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(MobileSpacing.xl),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_dashboardError != null)
            _MealBookingError(
              message: _dashboardError!,
              onRetry: () {
                if (entityId != null) _loadDashboard(entityId);
              },
            )
          else if (_dashboard != null) ...[
            _MealMetricGrid(
              metrics: [
                (
                  'Credit balance',
                  _money(
                    _dashboard!['totalCreditBalance'],
                    _selectedEntity?['currency'],
                  ),
                ),
                (
                  'Active members',
                  '${_dashboard!['activeMembers'] ?? 0} / ${_dashboard!['totalMembers'] ?? 0}',
                ),
                ('Orders today', '${_dashboard!['ordersToday'] ?? 0}'),
                (
                  'Spend this week',
                  _money(
                    _dashboard!['spendThisWeek'],
                    _selectedEntity?['currency'],
                  ),
                ),
              ],
            ),
            const SizedBox(height: MobileSpacing.sectionTop),
            Text(
              'Recent contract orders',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: MobileSpacing.xs),
            ..._asMaps(
              _dashboard!['recentOrders'],
            ).map((order) => _MealOrderCard(order: order, recent: true)),
            if (_asMaps(_dashboard!['recentOrders']).isEmpty)
              const _MealBookingEmpty(
                message: 'No recent orders for this entity.',
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildOrders() {
    final dateLabel = _dateKey(_ordersDate);
    return Column(
      children: [
        ListTile(
          title: Text('Orders · $dateLabel'),
          subtitle: const Text('Daily contract meal orders'),
          trailing: IconButton(
            tooltip: 'Choose date',
            onPressed: _chooseOrdersDate,
            icon: const Icon(Icons.calendar_today_outlined),
          ),
        ),
        Expanded(
          child: _loadingOrders
              ? const Center(child: CircularProgressIndicator())
              : _ordersError != null
              ? _MealBookingError(message: _ordersError!, onRetry: _loadOrders)
              : _orders.isEmpty
              ? RefreshIndicator(
                  onRefresh: _loadOrders,
                  child: ListView(
                    children: const [
                      SizedBox(height: MobileLayout.previewContentHeight),
                      _MealBookingEmpty(
                        message: 'No contract orders for this date.',
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadOrders,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      MobileSpacing.fieldInset,
                      0,
                      MobileSpacing.fieldInset,
                      MobileSpacing.sectionTop,
                    ),
                    itemCount: _orders.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: MobileSpacing.xs),
                    itemBuilder: (context, index) =>
                        _MealOrderCard(order: _orders[index]),
                  ),
                ),
        ),
      ],
    );
  }
}

class _MealMetricGrid extends StatelessWidget {
  const _MealMetricGrid({required this.metrics});

  final List<(String, String)> metrics;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = (constraints.maxWidth - 10) / 2;
      return Wrap(
        spacing: MobileSpacing.buttonVertical,
        runSpacing: MobileSpacing.buttonVertical,
        children: [
          for (final (label, value) in metrics)
            SizedBox(
              width: width,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(MobileSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: MobileSpacing.dense),
                      Text(
                        value,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _MealOrderCard extends StatelessWidget {
  const _MealOrderCard({required this.order, this.recent = false});

  final Map<String, dynamic> order;
  final bool recent;

  @override
  Widget build(BuildContext context) {
    final member = _text(order, ['memberName']) ?? 'Member';
    final menuItem = _text(order, ['menuItemName']) ?? 'Meal order';
    final subtitle = [
      _text(order, ['entityName']),
      _text(order, ['mealType']),
      if (!recent) 'Qty ${order['quantity'] ?? 1}',
    ].whereType<String>().where((part) => part.isNotEmpty).join(' · ');
    return Card(
      child: ListTile(
        title: Text('$member · $menuItem'),
        subtitle: Text(
          [
            subtitle,
            _text(order, ['status']),
            if (recent) _dateOnly(_text(order, ['mealDate'])),
          ].whereType<String>().where((part) => part.isNotEmpty).join('\n'),
        ),
        isThreeLine: subtitle.isNotEmpty,
        trailing: recent
            ? Text(_money(order['totalPrice'], order['currency']))
            : null,
      ),
    );
  }
}

class _MealBookingEmpty extends StatelessWidget {
  const _MealBookingEmpty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(MobileSpacing.lg),
    child: Text(message, textAlign: TextAlign.center),
  );
}

class _MealBookingError extends StatelessWidget {
  const _MealBookingError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.sync_problem_outlined),
          const SizedBox(height: MobileSpacing.xs),
          const Text('Meal booking data could not be loaded.'),
          const SizedBox(height: MobileSpacing.xxs),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: MobileSpacing.buttonVertical),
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

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

String? _text(dynamic record, List<String> keys) {
  if (record is! Map) return null;
  for (final key in keys) {
    final value = record[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }
  }
  return null;
}

List<Map<String, dynamic>> _asMaps(dynamic value) {
  if (value is! List) return [];
  return value
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
}

String _money(dynamic amount, dynamic currency) {
  final value = amount is num ? amount.toDouble() : double.tryParse('$amount');
  final code = currency?.toString();
  if (value == null) return '—';
  return '${code == null || code.isEmpty ? '' : '$code '}${value.toStringAsFixed(2)}';
}

String _dateOnly(String? value) {
  if (value == null || value.length < 10) return '';
  return value.substring(0, 10);
}
