import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

class StorefrontRegistrationsScreen extends StatefulWidget {
  const StorefrontRegistrationsScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<StorefrontRegistrationsScreen> createState() =>
      _StorefrontRegistrationsScreenState();
}

class _StorefrontRegistrationsScreenState
    extends State<StorefrontRegistrationsScreen> {
  static const _statuses = [
    'PendingApproval',
    'Approved',
    'Rejected',
    'Suspended',
    'All',
  ];
  static const _labels = {
    'PendingApproval': 'Pending',
    'Approved': 'Approved',
    'Rejected': 'Rejected',
    'Suspended': 'Suspended',
    'All': 'All',
  };

  String _status = 'PendingApproval';
  List<Map<String, dynamic>> _registrations = [];
  bool _loading = true;
  String? _error;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final records = await hospitalityApi.getRows(
        'storefront/registrations',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: _status == 'All' ? const {} : {'status': _status},
      );
      if (!mounted) return;
      setState(() {
        _registrations = records;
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

  String _label(Map<String, dynamic> record) {
    final team = _text(record, ['teamName']);
    if (team != null) return team;
    final name = [
      _text(record, ['firstName']),
      _text(record, ['lastName']),
    ].whereType<String>().where((part) => part.isNotEmpty).join(' ');
    return name.isEmpty ? _text(record, ['email']) ?? 'Customer' : name;
  }

  Future<void> _approve(Map<String, dynamic> registration) async {
    final id = _text(registration, ['id']);
    if (id == null) return;
    await _run(id, () async {
      await hospitalityApi.postJson(
        'storefront/registrations/$id/approve',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      return '${_label(registration)} approved.';
    });
  }

  Future<void> _reject(Map<String, dynamic> registration) async {
    final id = _text(registration, ['id']);
    if (id == null) return;
    final reason = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reject registration'),
        content: TextField(
          controller: reason,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Reason'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, reason.text.trim()),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    reason.dispose();
    if (value == null || value.isEmpty || !mounted) return;
    await _run(id, () async {
      await hospitalityApi.postJson(
        'storefront/registrations/$id/reject',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'reason': value},
      );
      return '${_label(registration)} rejected.';
    });
  }

  Future<void> _run(String id, Future<String> Function() action) async {
    setState(() => _busyId = id);
    try {
      final message = await action();
      if (!mounted) return;
      _message(message);
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Storefront signups'),
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
    ),
    body: Column(
      children: [
        SizedBox(
          height: MobileLayout.signupFilterRailHeight,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: MobileSpacing.sm,
              vertical: MobileSpacing.xxsPlus,
            ),
            children: [
              for (final status in _statuses)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MobileSpacing.xxs,
                  ),
                  child: ChoiceChip(
                    label: Text(_labels[status]!),
                    selected: _status == status,
                    onSelected: (selected) {
                      if (selected) setState(() => _status = status);
                      if (selected) _load();
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? _StorefrontError(message: _error!, onRetry: _load)
              : _registrations.isEmpty
              ? const _StorefrontEmpty(
                  message: 'No registrations match this status.',
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
                    itemCount: _registrations.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: MobileSpacing.xs),
                    itemBuilder: (context, index) {
                      final registration = _registrations[index];
                      final id = _text(registration, ['id']);
                      final status =
                          _text(registration, ['status']) ?? 'Unknown';
                      return Card(
                        child: ExpansionTile(
                          title: Text(
                            _label(registration),
                            style: const TextStyle(
                              color: enamel,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            '${_text(registration, ['entityType']) ?? 'Customer'} · '
                            '$status · ${_text(registration, ['email']) ?? 'No email'}',
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(
                            MobileSpacing.md,
                            0,
                            MobileSpacing.md,
                            MobileSpacing.fieldInset,
                          ),
                          children: [
                            for (final field in registration.entries)
                              if (field.value != null &&
                                  field.value is! Map &&
                                  field.value is! List)
                                _KeyValueLine(
                                  label: field.key,
                                  value: field.value.toString(),
                                ),
                            if (status == 'PendingApproval' && id != null)
                              Wrap(
                                spacing: MobileSpacing.xs,
                                children: [
                                  OutlinedButton(
                                    onPressed: _busyId == id
                                        ? null
                                        : () => _reject(registration),
                                    child: const Text('Reject'),
                                  ),
                                  FilledButton(
                                    onPressed: _busyId == id
                                        ? null
                                        : () => _approve(registration),
                                    child: Text(
                                      _busyId == id ? 'Saving…' : 'Approve',
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    ),
  );
}

class StorefrontDashboardScreen extends StatefulWidget {
  const StorefrontDashboardScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<StorefrontDashboardScreen> createState() =>
      _StorefrontDashboardScreenState();
}

class _StorefrontDashboardScreenState extends State<StorefrontDashboardScreen> {
  static const _filters = ['All', 'Active', 'Pending', 'Rejected'];

  List<Map<String, dynamic>> _accounts = [];
  bool _loading = true;
  String? _error;
  String _filter = 'All';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final accounts = await _loadStorefrontAccounts(widget.session.tenant);
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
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

  List<Map<String, dynamic>> get _visibleAccounts => _accounts.where((account) {
    final status = _text(account, ['status']);
    return switch (_filter) {
      'Active' => account['isActive'] == true,
      'Pending' => status == 'PendingApproval',
      'Rejected' => status == 'Rejected',
      _ => true,
    };
  }).toList();

  List<(String, int)> get _signupActivity {
    final today = DateTime.now();
    final firstDay = DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(const Duration(days: 6));
    return [
      for (var offset = 0; offset < 7; offset++)
        (
          _weekdayLabel(firstDay.add(Duration(days: offset))),
          _accounts.where((account) {
            final created = DateTime.tryParse(
              _text(account, ['createdAt']) ?? '',
            );
            if (created == null) return false;
            final day = DateTime(created.year, created.month, created.day);
            return day == firstDay.add(Duration(days: offset));
          }).length,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final active = _accounts
        .where((account) => account['isActive'] == true)
        .length;
    final pending = _accounts
        .where((account) => _text(account, ['status']) == 'PendingApproval')
        .length;
    final teams = _accounts
        .where((account) => _text(account, ['entityType']) == 'Team')
        .length;
    final recent = [..._visibleAccounts]
      ..sort((left, right) {
        final leftDate = DateTime.tryParse(_text(left, ['createdAt']) ?? '');
        final rightDate = DateTime.tryParse(_text(right, ['createdAt']) ?? '');
        return (rightDate ?? DateTime(0)).compareTo(leftDate ?? DateTime(0));
      });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Storefront dashboard'),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _StorefrontError(message: _error!, onRetry: _load)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(MobileSpacing.md),
                children: [
                  Text(
                    'Subscriber overview',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: MobileSpacing.sm),
                  _StorefrontMetricGrid(
                    metrics: [
                      ('Customer accounts', _accounts.length),
                      ('Active subscribers', active),
                      ('Pending signups', pending),
                      ('Team accounts', teams),
                    ],
                  ),
                  const SizedBox(height: MobileSpacing.lg),
                  Text(
                    'Signups · last 7 days',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: MobileSpacing.buttonVertical),
                  _SignupActivityChart(activity: _signupActivity),
                  const SizedBox(height: MobileSpacing.lg),
                  Text(
                    'Recent subscribers',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: MobileSpacing.xs),
                  SizedBox(
                    height: MobileTouchTarget.minimum,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final filter in _filters)
                          Padding(
                            padding: const EdgeInsets.only(
                              right: MobileSpacing.xs,
                            ),
                            child: ChoiceChip(
                              label: Text(filter),
                              selected: _filter == filter,
                              onSelected: (selected) {
                                if (selected) setState(() => _filter = filter);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  for (final account in recent.take(10))
                    Card(
                      child: ListTile(
                        title: Text(_accountLabel(account)),
                        subtitle: Text(
                          '${_text(account, ['entityType']) ?? 'Customer'} · '
                          '${_text(account, ['status']) ?? 'Unknown'} · '
                          '${_dateOnly(_text(account, ['createdAt']))}',
                        ),
                        trailing: account['isActive'] == true
                            ? const Icon(Icons.check_circle_outline)
                            : null,
                      ),
                    ),
                  if (recent.isEmpty)
                    const _StorefrontEmpty(
                      message: 'No subscribers match this filter.',
                    ),
                ],
              ),
            ),
    );
  }
}

class _StorefrontMetricGrid extends StatelessWidget {
  const _StorefrontMetricGrid({required this.metrics});

  final List<(String, int)> metrics;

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
                        '$value',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: enamel,
                          fontWeight: FontWeight.w700,
                        ),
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

class _SignupActivityChart extends StatelessWidget {
  const _SignupActivityChart({required this.activity});

  final List<(String, int)> activity;

  @override
  Widget build(BuildContext context) {
    final maximum = activity.fold<int>(
      0,
      (largest, day) => day.$2 > largest ? day.$2 : largest,
    );
    return SizedBox(
      height: MobileLayout.signupActivityChartHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (label, count) in activity)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MobileSpacing.tight,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      '$count',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                    const SizedBox(height: MobileSpacing.xxs),
                    Container(
                      height: maximum == 0 ? 4 : 58 * count / maximum,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: BorderRadius.circular(
                          MobileRadius.compact,
                        ),
                      ),
                    ),
                    const SizedBox(height: MobileSpacing.xxsPlus),
                    Text(label, style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class StorefrontOperationsScreen extends StatefulWidget {
  const StorefrontOperationsScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<StorefrontOperationsScreen> createState() =>
      _StorefrontOperationsScreenState();
}

class _StorefrontOperationsScreenState
    extends State<StorefrontOperationsScreen> {
  List<Map<String, dynamic>> _accounts = [];
  Map<String, dynamic>? _selected;
  final Map<String, List<Map<String, dynamic>>> _data = {};
  bool _loadingAccounts = true;
  bool _loadingDetails = false;
  String? _error;
  String? _detailError;
  String? _busyAction;
  Map<String, dynamic>? _teamSummary;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    setState(() {
      _loadingAccounts = true;
      _error = null;
    });
    try {
      final accounts = await _loadStorefrontAccounts(widget.session.tenant);
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _loadingAccounts = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loadingAccounts = false;
      });
    }
  }

  Future<void> _selectAccount(Map<String, dynamic> account) async {
    setState(() {
      _selected = account;
      _data.clear();
      _teamSummary = null;
      _detailError = null;
      _loadingDetails = true;
    });
    final id = _text(account, ['id']);
    if (id == null) return;
    final isTeam = account['contractEntityId'] != null;
    final endpoints = <String, String>{
      'Orders': 'storefront/admin/accounts/$id/orders',
      'Templates': 'storefront/admin/accounts/$id/templates',
      if (isTeam) 'Invites': 'storefront/admin/teams/$id/invites',
      if (isTeam) 'Members': 'storefront/admin/teams/$id/members',
      if (isTeam) 'Meal orders': 'storefront/admin/teams/$id/meal-orders',
      if (isTeam) 'Invoices': 'storefront/admin/teams/$id/invoices',
    };
    final entries = endpoints.entries.toList();
    try {
      final responses = await Future.wait<dynamic>([
        ...entries.map(
          (entry) => hospitalityApi.getRows(
            entry.value,
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
          ),
        ),
        if (isTeam)
          hospitalityApi.getJson(
            'storefront/admin/teams/$id/summary',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
          ),
      ]);
      final summaryResponse = isTeam ? responses.last : null;
      if (isTeam && summaryResponse is! Map) {
        throw const ApiFailure('The team summary response is invalid.');
      }
      if (!mounted) return;
      setState(() {
        _data.addEntries([
          for (var index = 0; index < entries.length; index++)
            MapEntry(
              entries[index].key,
              (responses[index] as List<Map<String, dynamic>>),
            ),
        ]);
        _teamSummary = summaryResponse is Map
            ? Map<String, dynamic>.from(summaryResponse)
            : null;
        _loadingDetails = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _detailError = error.toString();
        _loadingDetails = false;
      });
    }
  }

  Future<void> _memberAction(String memberId, {required bool suspend}) async {
    final accountId = _text(_selected, ['id']);
    if (accountId == null) return;
    final action = suspend ? 'suspend' : 'reactivate';
    await _runAction('member-$memberId', () async {
      await hospitalityApi.postJson(
        'storefront/admin/teams/$accountId/members/$memberId/$action',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      return 'Team member ${suspend ? 'suspended' : 'reactivated'}.';
    });
  }

  Future<void> _revokeInvite(String inviteId) async {
    final accountId = _text(_selected, ['id']);
    if (accountId == null) return;
    await _runAction('invite-$inviteId', () async {
      await hospitalityApi.deleteJson(
        'storefront/admin/teams/$accountId/invites/$inviteId',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      return 'Invitation revoked.';
    });
  }

  Future<void> _runAction(String key, Future<String> Function() request) async {
    setState(() => _busyAction = key);
    try {
      final result = await request();
      if (mounted) _message(result);
      final selected = _selected;
      if (selected != null) await _selectAccount(selected);
    } catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Storefront operations'),
      actions: [
        IconButton(onPressed: _loadAccounts, icon: const Icon(Icons.refresh)),
      ],
    ),
    body: _loadingAccounts
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _StorefrontError(message: _error!, onRetry: _loadAccounts)
        : RefreshIndicator(
            onRefresh: _loadAccounts,
            child: ListView(
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              children: [
                Text(
                  'Customer accounts · ${_accounts.length}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: enamel,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: _text(_selected, ['id']),
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Account'),
                  items: [
                    for (final account in _accounts)
                      if (_text(account, ['id']) case final id?)
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            _accountLabel(account),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  ],
                  onChanged: (id) {
                    if (id == null) return;
                    final account = _accounts.firstWhere(
                      (item) => _text(item, ['id']) == id,
                    );
                    _selectAccount(account);
                  },
                ),
                if (_selected != null) ...[
                  const SizedBox(height: MobileSpacing.buttonVertical),
                  _AccountSummary(account: _selected!),
                  if (_teamSummary != null) ...[
                    const SizedBox(height: MobileSpacing.fieldInset),
                    _TeamSummarySection(summary: _teamSummary!),
                  ],
                  for (final section in _data.entries) ...[
                    const SizedBox(height: MobileSpacing.fieldInset),
                    _RecordsSection(
                      title: section.key,
                      records: section.value,
                      sectionKey: section.key,
                      busyAction: _busyAction,
                      onMemberAction: _memberAction,
                      onRevokeInvite: _revokeInvite,
                    ),
                  ],
                  if (_detailError != null)
                    _StorefrontError(
                      message: _detailError!,
                      onRetry: () {
                        final account = _selected;
                        if (account != null) _selectAccount(account);
                      },
                    ),
                  if (_loadingDetails)
                    const Padding(
                      padding: EdgeInsets.all(MobileSpacing.sectionTop),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                ] else
                  const Padding(
                    padding: EdgeInsets.only(top: MobileSpacing.xl),
                    child: _StorefrontEmpty(
                      message:
                          'Select an account to load its orders and team operations.',
                    ),
                  ),
              ],
            ),
          ),
  );
}

class _TeamSummarySection extends StatelessWidget {
  const _TeamSummarySection({required this.summary});

  final Map<String, dynamic> summary;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Team summary',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: enamel,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
          for (final field in summary.entries)
            if (field.value != null &&
                field.value is! Map &&
                field.value is! List)
              _KeyValueLine(label: field.key, value: field.value.toString()),
          if (summary['recentLedger'] is List) ...[
            const SizedBox(height: MobileSpacing.buttonVertical),
            Text(
              'Recent ledger activity',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final record in _asRecordMaps(summary['recentLedger']).take(5))
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_text(record, ['type']) ?? 'Ledger entry'),
                subtitle: Text(
                  [
                        _text(record, ['description']),
                        _text(record, ['at']),
                      ]
                      .whereType<String>()
                      .where((value) => value.isNotEmpty)
                      .join(' · '),
                ),
                trailing: Text(_text(record, ['amount']) ?? '', maxLines: 1),
              ),
          ],
        ],
      ),
    ),
  );
}

class StorefrontSettingsScreen extends StatefulWidget {
  const StorefrontSettingsScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<StorefrontSettingsScreen> createState() =>
      _StorefrontSettingsScreenState();
}

class _StorefrontSettingsScreenState extends State<StorefrontSettingsScreen> {
  static const _supportedBlockTypes = [
    'hero',
    'text',
    'image',
    'menu',
    'rooms',
    'tour-packages',
    'cta',
  ];
  static const _editableFields = {
    'shopName',
    'storefrontSlug',
    'tagline',
    'description',
    'logoUrl',
    'bannerImageUrl',
    'wallpaperUrl',
    'primaryColor',
    'headerContent',
    'footerContent',
    'contactPhone',
    'contactEmail',
    'address',
    'openingHours',
    'pausedMessage',
    'termsAndConditions',
    'privacyPolicy',
  };
  final Map<String, TextEditingController> _controllers = {};
  final TextEditingController _pageBackgroundColor = TextEditingController();
  final Map<String, TextEditingController> _pageBuilderControllers = {};
  final Map<String, String> _newBlockTypes = {};
  final Set<String> _expandedPageBuilderSections = {};
  final Set<String> _expandedPageBuilderBlocks = {};
  final Set<String> _uploadingImages = {};
  Map<String, dynamic> _settings = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;
  int _idSequence = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final controller in _pageBuilderControllers.values) {
      controller.dispose();
    }
    _pageBackgroundColor.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await hospitalityApi.getJson(
        'storefront/settings',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (result is! Map) {
        throw const ApiFailure('The storefront settings response is invalid.');
      }
      if (!mounted) return;
      final settings = Map<String, dynamic>.from(result);
      for (final key in _editableFields) {
        _controllers[key]?.dispose();
        _controllers[key] = TextEditingController(
          text: settings[key]?.toString() ?? '',
        );
      }
      settings['pageBuilder'] = _normalizePageBuilder(
        settings['pageBuilder'],
        settings,
      );
      for (final controller in _pageBuilderControllers.values) {
        controller.dispose();
      }
      _pageBuilderControllers.clear();
      _newBlockTypes.clear();
      _expandedPageBuilderSections.clear();
      _expandedPageBuilderBlocks.clear();
      final sections = _asRecordMaps(
        _recordMap(settings['pageBuilder'])['sections'],
      );
      if (sections.isNotEmpty) {
        final firstSectionId = _text(sections.first, ['id']);
        if (firstSectionId != null) {
          _expandedPageBuilderSections.add(firstSectionId);
          final firstBlock = _asRecordMaps(sections.first['blocks']);
          final firstBlockId = firstBlock.isEmpty
              ? null
              : _text(firstBlock.first, ['id']);
          if (firstBlockId != null) {
            _expandedPageBuilderBlocks.add(firstBlockId);
          }
        }
      }
      _pageBackgroundColor.text =
          _recordMap(
            _recordMap(settings['pageBuilder'])['theme'],
          )['backgroundColor']?.toString() ??
          '';
      _controllers['minOrderAmount']?.dispose();
      _controllers['minOrderAmount'] = TextEditingController(
        text: (settings['minOrderAmount'] ?? 0).toString(),
      );
      if (!mounted) return;
      setState(() {
        _settings = settings;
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

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final payload = Map<String, dynamic>.from(_settings);
    for (final key in _editableFields) {
      final value = _controllers[key]?.text.trim() ?? '';
      payload[key] = value.isEmpty ? null : value;
    }
    final minimumOrder = double.tryParse(
      _controllers['minOrderAmount']?.text.trim() ?? '',
    );
    if (minimumOrder == null || minimumOrder < 0) {
      _message('Enter a valid, non-negative minimum order amount.');
      setState(() => _saving = false);
      return;
    }
    payload['minOrderAmount'] = minimumOrder;
    final pageBuilder = _recordMap(payload['pageBuilder']);
    final pageTheme = _recordMap(pageBuilder['theme']);
    payload['pageBuilder'] = {
      ...pageBuilder,
      'theme': {
        ...pageTheme,
        'backgroundColor': _pageBackgroundColor.text.trim().isEmpty
            ? null
            : _pageBackgroundColor.text.trim(),
        'primaryColor': payload['primaryColor'],
        'backgroundImageUrl': payload['wallpaperUrl'],
      },
    };
    try {
      await hospitalityApi.putJson(
        'storefront/settings',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: payload,
      );
      if (!mounted) return;
      _message('Storefront settings saved.');
    } catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  TextEditingController _pageBuilderController(
    String key,
    dynamic initialValue,
  ) => _pageBuilderControllers.putIfAbsent(
    key,
    () => TextEditingController(text: initialValue?.toString() ?? ''),
  );

  Future<String?> _uploadImageAsset({
    required String key,
    required String endpoint,
    required String responseKey,
    required String label,
  }) async {
    setState(() => _uploadingImages.add(key));
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) return null;
      final filename = file.name;
      final extension = filename.contains('.')
          ? filename.split('.').last.toLowerCase()
          : '';
      final contentType = switch (extension) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        _ => null,
      };
      if (contentType == null) {
        throw const ApiFailure('Choose a JPEG, PNG, WebP, or GIF image.');
      }
      final length = await file.length();
      if (length > 10 * 1024 * 1024 - 64 * 1024) {
        throw const ApiFailure('The image must be 10 MB or smaller.');
      }
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        throw const ApiFailure('The selected image could not be read.');
      }
      final response = await hospitalityApi.postMultipart(
        endpoint,
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        bytes: bytes,
        filename: filename,
        contentType: contentType,
      );
      if (response is! Map ||
          response[responseKey] is! String ||
          (response[responseKey] as String).trim().isEmpty) {
        throw ApiFailure('The $label upload response is invalid.');
      }
      return (response[responseKey] as String).trim();
    } catch (error) {
      if (mounted) _message(error.toString());
      return null;
    } finally {
      if (mounted) setState(() => _uploadingImages.remove(key));
    }
  }

  Future<void> _uploadStorefrontImage(String field) async {
    final settings = {
      'logoUrl': ('logo', 'Logo'),
      'bannerImageUrl': ('banner', 'Banner image'),
      'wallpaperUrl': ('wallpaper', 'Wallpaper'),
    }[field];
    if (settings == null) return;
    final (endpointSuffix, label) = settings;
    final uploadedUrl = await _uploadImageAsset(
      key: field,
      endpoint: 'storefront/settings/$endpointSuffix',
      responseKey: field,
      label: label,
    );
    if (uploadedUrl == null || !mounted) return;
    setState(() {
      _controllers[field]?.text = uploadedUrl;
      _settings[field] = uploadedUrl;
      if (field == 'wallpaperUrl') {
        final pageBuilder = _recordMap(_settings['pageBuilder']);
        final theme = _recordMap(pageBuilder['theme']);
        _settings['pageBuilder'] = {
          ...pageBuilder,
          'theme': {...theme, 'backgroundImageUrl': uploadedUrl},
        };
      }
    });
    _message('$label uploaded and saved.');
  }

  Future<void> _uploadPageBuilderBlockImage(
    String blockId,
    String sectionId,
  ) async {
    final uploadedUrl = await _uploadImageAsset(
      key: 'block:$blockId',
      endpoint: 'storefront/settings/page-builder-image',
      responseKey: 'imageUrl',
      label: 'page-builder image',
    );
    if (uploadedUrl == null || !mounted) return;
    _pageBuilderController('$blockId:imageUrl', uploadedUrl).text = uploadedUrl;
    _updatePageBuilderBlock(sectionId, blockId, {'imageUrl': uploadedUrl});
    _message('Block image uploaded. Save settings to publish it.');
  }

  void _updatePageBuilderTheme(String key, dynamic value) {
    final pageBuilder = _recordMap(_settings['pageBuilder']);
    final theme = _recordMap(pageBuilder['theme']);
    setState(() {
      _settings['pageBuilder'] = {
        ...pageBuilder,
        'theme': {...theme, key: value},
      };
    });
  }

  void _setSectionVisibility(String sectionId, bool visible) {
    final pageBuilder = _recordMap(_settings['pageBuilder']);
    final sections = _asRecordMaps(pageBuilder['sections']);
    setState(() {
      _settings['pageBuilder'] = {
        ...pageBuilder,
        'sections': [
          for (final section in sections)
            if (_text(section, ['id']) == sectionId)
              {...section, 'visible': visible}
            else
              section,
        ],
      };
    });
  }

  void _updatePageBuilderSection(
    String sectionId,
    Map<String, dynamic> changes,
  ) {
    final pageBuilder = _recordMap(_settings['pageBuilder']);
    final sections = _asRecordMaps(pageBuilder['sections']);
    setState(() {
      _settings['pageBuilder'] = {
        ...pageBuilder,
        'sections': [
          for (final section in sections)
            if (_text(section, ['id']) == sectionId)
              {...section, ...changes}
            else
              section,
        ],
      };
    });
  }

  void _updatePageBuilderBlock(
    String sectionId,
    String blockId,
    Map<String, dynamic> changes,
  ) {
    final pageBuilder = _recordMap(_settings['pageBuilder']);
    final sections = _asRecordMaps(pageBuilder['sections']);
    setState(() {
      _settings['pageBuilder'] = {
        ...pageBuilder,
        'sections': [
          for (final section in sections)
            if (_text(section, ['id']) == sectionId)
              {
                ...section,
                'blocks': [
                  for (final block in _asRecordMaps(section['blocks']))
                    if (_text(block, ['id']) == blockId)
                      {...block, ...changes}
                    else
                      block,
                ],
              }
            else
              section,
        ],
      };
    });
  }

  String _newPageBuilderId() =>
      'mobile-${DateTime.now().microsecondsSinceEpoch}-${_idSequence++}';

  void _disposePageBuilderControllers(String prefix) {
    final keys = _pageBuilderControllers.keys
        .where((key) => key.startsWith(prefix))
        .toList();
    for (final key in keys) {
      _pageBuilderControllers.remove(key)?.dispose();
    }
  }

  void _addPageBuilderSection() {
    final pageBuilder = _recordMap(_settings['pageBuilder']);
    final sections = _asRecordMaps(pageBuilder['sections']);
    if (sections.length >= 20) {
      _message('A storefront page can have up to 20 sections.');
      return;
    }
    final sectionId = _newPageBuilderId();
    _expandedPageBuilderSections.add(sectionId);
    setState(() {
      _settings['pageBuilder'] = {
        ...pageBuilder,
        'sections': [
          ...sections,
          {
            'id': sectionId,
            'name': 'New section',
            'visible': true,
            'blocks': <Map<String, dynamic>>[],
          },
        ],
      };
    });
  }

  void _addPageBuilderBlock(String sectionId, String type) {
    if (!_supportedBlockTypes.contains(type)) {
      _message('Choose a supported block type.');
      return;
    }
    final pageBuilder = _recordMap(_settings['pageBuilder']);
    final sections = _asRecordMaps(pageBuilder['sections']);
    final section = sections.firstWhere(
      (item) => _text(item, ['id']) == sectionId,
      orElse: () => <String, dynamic>{},
    );
    if (section.isEmpty) return;
    final blocks = _asRecordMaps(section['blocks']);
    if (blocks.length >= 20) {
      _message('A section can have up to 20 blocks.');
      return;
    }
    final (title, text, span, rowSpan) = switch (type) {
      'hero' => (
        'Welcome to our store',
        'Introduce what makes your venue special.',
        12,
        5,
      ),
      'text' => (
        'A little about us',
        'Share a useful note or a short story.',
        12,
        4,
      ),
      'image' => ('A visual moment', null, 6, 5),
      'menu' => ('Popular today', null, 12, 8),
      'rooms' => ('Stay with us', null, 12, 8),
      'tour-packages' => ('Explore experiences', null, 12, 8),
      _ => ('Ready to order?', 'Give customers a clear next step.', 6, 4),
    };
    final nextRow = blocks.fold<int>(0, (maxRow, block) {
      final row = block['row'] is num ? (block['row'] as num).toInt() : 0;
      final height = block['rowSpan'] is num
          ? (block['rowSpan'] as num).toInt()
          : 1;
      return (row + height) > maxRow ? row + height : maxRow;
    });
    final blockId = _newPageBuilderId();
    final block = <String, dynamic>{
      'id': blockId,
      'type': type,
      'column': 0,
      'row': nextRow.clamp(0, 20 - rowSpan),
      'columnSpan': span,
      'rowSpan': rowSpan,
      'title': title,
      'text': text,
      'imageUrl': null,
      'buttonLabel': type == 'hero' || type == 'cta' ? 'Browse the menu' : null,
      'buttonUrl': type == 'hero' || type == 'cta' ? '#menu' : null,
      'productCategory': null,
      'contentLayout': 'grid',
      'columns': 3,
      'hoverEffect': 'lift',
      'backgroundColor': null,
      'textColor': null,
      'alignment': 'left',
      'borderRadius': 16,
    };
    _expandedPageBuilderBlocks.add(blockId);
    _expandedPageBuilderSections.add(sectionId);
    setState(() {
      _settings['pageBuilder'] = {
        ...pageBuilder,
        'sections': [
          for (final current in sections)
            if (_text(current, ['id']) == sectionId)
              {
                ...current,
                'blocks': [...blocks, block],
              }
            else
              current,
        ],
      };
    });
  }

  Future<void> _removePageBuilderBlock(
    String sectionId,
    Map<String, dynamic> block,
  ) async {
    final blockId = _text(block, ['id']);
    if (blockId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this block?'),
        content: Text(
          '“${_text(block, ['title']) ?? 'Untitled block'}” will be removed from the page.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove block'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _disposePageBuilderControllers('$blockId:');
    _expandedPageBuilderBlocks.remove(blockId);
    final pageBuilder = _recordMap(_settings['pageBuilder']);
    final sections = _asRecordMaps(pageBuilder['sections']);
    setState(() {
      _settings['pageBuilder'] = {
        ...pageBuilder,
        'sections': [
          for (final section in sections)
            if (_text(section, ['id']) == sectionId)
              {
                ...section,
                'blocks': _asRecordMaps(
                  section['blocks'],
                ).where((item) => _text(item, ['id']) != blockId).toList(),
              }
            else
              section,
        ],
      };
    });
  }

  Future<void> _removePageBuilderSection(String sectionId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this section?'),
        content: const Text('The section and all its blocks will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove section'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final pageBuilder = _recordMap(_settings['pageBuilder']);
    final sections = _asRecordMaps(pageBuilder['sections']);
    _disposePageBuilderControllers('section:$sectionId:');
    final removedSection = sections.where(
      (section) => _text(section, ['id']) == sectionId,
    );
    if (removedSection.isNotEmpty) {
      for (final block in _asRecordMaps(removedSection.first['blocks'])) {
        final blockId = _text(block, ['id']);
        if (blockId != null) {
          _disposePageBuilderControllers('$blockId:');
          _expandedPageBuilderBlocks.remove(blockId);
        }
      }
    }
    _expandedPageBuilderSections.remove(sectionId);
    setState(() {
      _settings['pageBuilder'] = {
        ...pageBuilder,
        'sections': sections
            .where((section) => _text(section, ['id']) != sectionId)
            .toList(),
      };
    });
  }

  Uri? _imagePreviewUri(String? value) {
    if (value == null || value.isEmpty) return null;
    final parsed = Uri.tryParse(value);
    if (parsed == null) return null;
    if (parsed.scheme == 'https' && parsed.host.isNotEmpty) return parsed;
    if (parsed.hasScheme ||
        !parsed.path.startsWith('/') ||
        parsed.path.startsWith('//') ||
        parsed.path.contains('\\')) {
      return null;
    }
    return Uri.parse(HospitalityApi.defaultBaseUrl).resolve(value);
  }

  Widget _pageBuilderTextField({
    required String controllerKey,
    required dynamic initialValue,
    required String label,
    required ValueChanged<String> onChanged,
    int maxLength = 200,
    int maxLines = 1,
    String? helperText,
  }) => TextField(
    controller: _pageBuilderController(controllerKey, initialValue),
    maxLength: maxLength,
    minLines: maxLines == 1 ? 1 : 2,
    maxLines: maxLines,
    decoration: InputDecoration(labelText: label, helperText: helperText),
    onChanged: onChanged,
  );

  Widget _imagePreview(String? value, {double height = 120}) {
    final uri = _imagePreviewUri(value);
    if (uri == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: MobileSpacing.xs),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MobileRadius.compactLarge),
        child: Image.network(
          uri.toString(),
          height: height,
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => const SizedBox(
            height: MobileLayout.imagePreviewErrorHeight,
            child: Center(child: Text('Image preview could not be loaded.')),
          ),
        ),
      ),
    );
  }

  Widget _pageBuilderBlockEditor(String sectionId, Map<String, dynamic> block) {
    final blockId = _text(block, ['id']) ?? '';
    final type = _optionValue(block['type'], _supportedBlockTypes, 'text');
    final title = _text(block, ['title']) ?? '';
    final imageUrl = _text(block, ['imageUrl']);
    final imageKey = 'block:$blockId';
    final isCatalogBlock = const {
      'menu',
      'rooms',
      'tour-packages',
    }.contains(type);
    final expanded = _expandedPageBuilderBlocks.contains(blockId);
    final fields = expanded
        ? <Widget>[
            _pageBuilderTextField(
              controllerKey: '$blockId:title',
              initialValue: title,
              label: 'Heading',
              maxLength: 200,
              onChanged: (value) => _updatePageBuilderBlock(
                sectionId,
                blockId,
                {'title': value.isEmpty ? null : value},
              ),
            ),
            if (type != 'menu')
              _pageBuilderTextField(
                controllerKey: '$blockId:text',
                initialValue: block['text'],
                label: 'Supporting text',
                maxLength: 2000,
                maxLines: 4,
                onChanged: (value) => _updatePageBuilderBlock(
                  sectionId,
                  blockId,
                  {'text': value.isEmpty ? null : value},
                ),
              ),
            if (type == 'hero' || type == 'image') ...[
              _pageBuilderTextField(
                controllerKey: '$blockId:imageUrl',
                initialValue: imageUrl,
                label: 'Image URL',
                maxLength: 500,
                helperText: 'Use an HTTPS image link or upload an image below.',
                onChanged: (value) => _updatePageBuilderBlock(
                  sectionId,
                  blockId,
                  {'imageUrl': value.isEmpty ? null : value},
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _uploadingImages.contains(imageKey)
                      ? null
                      : () => _uploadPageBuilderBlockImage(blockId, sectionId),
                  icon: _uploadingImages.contains(imageKey)
                      ? const SizedBox(
                          width: MobileSpacing.sectionTop,
                          height: MobileSpacing.sectionTop,
                          child: CircularProgressIndicator(
                            strokeWidth: MobileLayout.progressStrokeWidth,
                          ),
                        )
                      : const Icon(Icons.upload_outlined),
                  label: Text(
                    _uploadingImages.contains(imageKey)
                        ? 'Uploading image…'
                        : 'Upload block image',
                  ),
                ),
              ),
              _imagePreview(imageUrl),
            ],
            if (type == 'hero' || type == 'cta') ...[
              _pageBuilderTextField(
                controllerKey: '$blockId:buttonLabel',
                initialValue: block['buttonLabel'],
                label: 'Button label',
                maxLength: 80,
                onChanged: (value) => _updatePageBuilderBlock(
                  sectionId,
                  blockId,
                  {'buttonLabel': value.isEmpty ? null : value},
                ),
              ),
              _pageBuilderTextField(
                controllerKey: '$blockId:buttonUrl',
                initialValue: block['buttonUrl'],
                label: 'Button link',
                maxLength: 500,
                helperText:
                    'Use a page path, an anchor such as #menu, or HTTPS.',
                onChanged: (value) => _updatePageBuilderBlock(
                  sectionId,
                  blockId,
                  {'buttonUrl': value.isEmpty ? null : value},
                ),
              ),
            ],
            if (isCatalogBlock) ...[
              _pageBuilderTextField(
                controllerKey: '$blockId:productCategory',
                initialValue: block['productCategory'],
                label: switch (type) {
                  'menu' => 'Menu category (optional)',
                  'rooms' => 'Room type (optional)',
                  _ => 'Tour category (optional)',
                },
                maxLength: 100,
                onChanged: (value) => _updatePageBuilderBlock(
                  sectionId,
                  blockId,
                  {'productCategory': value.isEmpty ? null : value},
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: _optionValue(block['contentLayout'], const [
                  'grid',
                  'list',
                  'featured',
                  'carousel',
                ], 'grid'),
                decoration: const InputDecoration(labelText: 'Arrangement'),
                items: const [
                  DropdownMenuItem(value: 'grid', child: Text('Product grid')),
                  DropdownMenuItem(value: 'list', child: Text('Compact list')),
                  DropdownMenuItem(
                    value: 'featured',
                    child: Text('Featured item'),
                  ),
                  DropdownMenuItem(
                    value: 'carousel',
                    child: Text('Horizontal carousel'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    _updatePageBuilderBlock(sectionId, blockId, {
                      'contentLayout': value,
                    });
                  }
                },
              ),
              DropdownButtonFormField<int>(
                initialValue: ((block['columns'] as num?)?.toInt() ?? 3).clamp(
                  2,
                  4,
                ),
                decoration: const InputDecoration(labelText: 'Columns'),
                items: const [
                  DropdownMenuItem(value: 2, child: Text('2 columns')),
                  DropdownMenuItem(value: 3, child: Text('3 columns')),
                  DropdownMenuItem(value: 4, child: Text('4 columns')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    _updatePageBuilderBlock(sectionId, blockId, {
                      'columns': value,
                    });
                  }
                },
              ),
              DropdownButtonFormField<String>(
                initialValue: _optionValue(block['hoverEffect'], const [
                  'none',
                  'lift',
                  'scale',
                  'glow',
                  'reveal',
                ], 'lift'),
                decoration: const InputDecoration(
                  labelText: 'Card hover effect',
                ),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('None')),
                  DropdownMenuItem(value: 'lift', child: Text('Lift')),
                  DropdownMenuItem(value: 'scale', child: Text('Scale')),
                  DropdownMenuItem(value: 'glow', child: Text('Brand glow')),
                  DropdownMenuItem(
                    value: 'reveal',
                    child: Text('Reveal details'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    _updatePageBuilderBlock(sectionId, blockId, {
                      'hoverEffect': value,
                    });
                  }
                },
              ),
            ],
            _pageBuilderTextField(
              controllerKey: '$blockId:backgroundColor',
              initialValue: block['backgroundColor'],
              label: 'Background colour',
              maxLength: 7,
              helperText: 'Hex colour such as #f7f5f0.',
              onChanged: (value) => _updatePageBuilderBlock(
                sectionId,
                blockId,
                {'backgroundColor': value.isEmpty ? null : value},
              ),
            ),
            _pageBuilderTextField(
              controllerKey: '$blockId:textColor',
              initialValue: block['textColor'],
              label: 'Text colour',
              maxLength: 7,
              helperText: 'Hex colour such as #111827.',
              onChanged: (value) => _updatePageBuilderBlock(
                sectionId,
                blockId,
                {'textColor': value.isEmpty ? null : value},
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: _optionValue(block['alignment'], const [
                'left',
                'center',
                'right',
              ], 'left'),
              decoration: const InputDecoration(labelText: 'Text alignment'),
              items: const [
                DropdownMenuItem(value: 'left', child: Text('Left')),
                DropdownMenuItem(value: 'center', child: Text('Center')),
                DropdownMenuItem(value: 'right', child: Text('Right')),
              ],
              onChanged: (value) {
                if (value != null) {
                  _updatePageBuilderBlock(sectionId, blockId, {
                    'alignment': value,
                  });
                }
              },
            ),
            _pageBuilderTextField(
              controllerKey: '$blockId:borderRadius',
              initialValue: block['borderRadius'] ?? 16,
              label: 'Corner radius (0–48 px)',
              maxLength: 2,
              onChanged: (value) {
                final radius = int.tryParse(value);
                if (radius != null) {
                  _updatePageBuilderBlock(sectionId, blockId, {
                    'borderRadius': radius.clamp(0, 48),
                  });
                }
              },
            ),
            Text(
              'Responsive position and size',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final (field, label, min, max) in <(String, String, int, int)>[
              (
                'column',
                'Start column',
                0,
                12 - ((block['columnSpan'] as num?)?.toInt() ?? 12),
              ),
              (
                'row',
                'Start row',
                0,
                20 - ((block['rowSpan'] as num?)?.toInt() ?? 1),
              ),
              (
                'columnSpan',
                'Width (columns)',
                1,
                12 - ((block['column'] as num?)?.toInt() ?? 0),
              ),
              (
                'rowSpan',
                'Height (rows)',
                1,
                20 - ((block['row'] as num?)?.toInt() ?? 0),
              ),
            ])
              _pageBuilderTextField(
                controllerKey: '$blockId:$field',
                initialValue: block[field],
                label: label,
                maxLength: 2,
                onChanged: (value) {
                  final number = int.tryParse(value);
                  if (number != null) {
                    _updatePageBuilderBlock(sectionId, blockId, {
                      field: number.clamp(min, max),
                    });
                  }
                },
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _removePageBuilderBlock(sectionId, block),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remove block'),
              ),
            ),
          ]
        : const <Widget>[];

    return ExpansionTile(
      key: PageStorageKey('page-builder-block-$blockId'),
      initiallyExpanded: expanded,
      onExpansionChanged: (value) => setState(() {
        if (value) {
          _expandedPageBuilderBlocks.add(blockId);
        } else {
          _expandedPageBuilderBlocks.remove(blockId);
        }
      }),
      tilePadding: EdgeInsets.zero,
      title: Text(title.isEmpty ? 'Untitled block' : title),
      subtitle: Text(type.replaceAll('-', ' ')),
      childrenPadding: const EdgeInsets.only(
        left: MobileSpacing.sm,
        right: MobileSpacing.xxs,
        bottom: MobileSpacing.sm,
      ),
      children: [
        for (final field in fields)
          Padding(
            padding: const EdgeInsets.only(
              bottom: MobileSpacing.buttonVertical,
            ),
            child: field,
          ),
      ],
    );
  }

  Widget _pageBuilderSectionEditor(Map<String, dynamic> section) {
    final sectionId = _text(section, ['id']) ?? '';
    final blocks = _asRecordMaps(section['blocks']);
    final expanded = _expandedPageBuilderSections.contains(sectionId);
    return ExpansionTile(
      key: PageStorageKey('page-builder-section-$sectionId'),
      initiallyExpanded: expanded,
      onExpansionChanged: (value) => setState(() {
        if (value) {
          _expandedPageBuilderSections.add(sectionId);
        } else {
          _expandedPageBuilderSections.remove(sectionId);
        }
      }),
      tilePadding: EdgeInsets.zero,
      leading: Switch(
        value: section['visible'] == true,
        onChanged: (visible) => _setSectionVisibility(sectionId, visible),
      ),
      title: Text(_text(section, ['name']) ?? 'Untitled section'),
      subtitle: Text(
        '${blocks.length} ${blocks.length == 1 ? 'block' : 'blocks'}',
      ),
      childrenPadding: const EdgeInsets.only(
        left: MobileSpacing.sm,
        right: MobileSpacing.xxs,
      ),
      children: !expanded
          ? const []
          : [
              _pageBuilderTextField(
                controllerKey: 'section:$sectionId:name',
                initialValue: section['name'],
                label: 'Section name',
                maxLength: 100,
                onChanged: (value) =>
                    _updatePageBuilderSection(sectionId, {'name': value}),
              ),
              for (final block in blocks)
                _pageBuilderBlockEditor(sectionId, block),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _optionValue(
                        _newBlockTypes[sectionId],
                        _supportedBlockTypes,
                        'text',
                      ),
                      decoration: const InputDecoration(
                        labelText: 'New block type',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'hero', child: Text('Hero')),
                        DropdownMenuItem(value: 'text', child: Text('Text')),
                        DropdownMenuItem(value: 'image', child: Text('Image')),
                        DropdownMenuItem(value: 'menu', child: Text('Menu')),
                        DropdownMenuItem(value: 'rooms', child: Text('Rooms')),
                        DropdownMenuItem(
                          value: 'tour-packages',
                          child: Text('Tour packages'),
                        ),
                        DropdownMenuItem(
                          value: 'cta',
                          child: Text('Call to action'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _newBlockTypes[sectionId] = value);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: MobileSpacing.xs),
                  IconButton.filledTonal(
                    tooltip: 'Add block',
                    onPressed: () => _addPageBuilderBlock(
                      sectionId,
                      _newBlockTypes[sectionId] ?? 'text',
                    ),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _removePageBuilderSection(sectionId),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Remove section and its blocks'),
                ),
              ),
            ],
    );
  }

  Widget _pageBuilderControls() {
    final pageBuilder = _recordMap(_settings['pageBuilder']);
    final theme = _recordMap(pageBuilder['theme']);
    final sections = _asRecordMaps(pageBuilder['sections']);
    final opacity = theme['overlayOpacity'] is num
        ? (theme['overlayOpacity'] as num).toDouble().clamp(0, 90).toDouble()
        : 18.0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.fieldInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Page layout',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: enamel,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextField(
              controller: _pageBackgroundColor,
              decoration: const InputDecoration(
                labelText: 'Page background color',
                helperText: 'Enter a hex color such as #f7f5f0.',
              ),
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _optionValue(theme['fontFamily'], const [
                'sans',
                'serif',
                'display',
              ], 'sans'),
              decoration: const InputDecoration(labelText: 'Page font'),
              items: const [
                DropdownMenuItem(value: 'sans', child: Text('Sans serif')),
                DropdownMenuItem(value: 'serif', child: Text('Serif')),
                DropdownMenuItem(value: 'display', child: Text('Display')),
              ],
              onChanged: (value) {
                if (value != null) {
                  _updatePageBuilderTheme('fontFamily', value);
                }
              },
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _optionValue(theme['contentWidth'], const [
                '960px',
                '1200px',
                '1440px',
                '100%',
              ], '1200px'),
              decoration: const InputDecoration(labelText: 'Content width'),
              items: const [
                DropdownMenuItem(value: '960px', child: Text('Narrow')),
                DropdownMenuItem(value: '1200px', child: Text('Standard')),
                DropdownMenuItem(value: '1440px', child: Text('Wide')),
                DropdownMenuItem(value: '100%', child: Text('Full width')),
              ],
              onChanged: (value) {
                if (value != null) {
                  _updatePageBuilderTheme('contentWidth', value);
                }
              },
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _optionValue(theme['wallpaperPosition'], const [
                'center',
                'top',
                'bottom',
              ], 'center'),
              decoration: const InputDecoration(
                labelText: 'Wallpaper position',
              ),
              items: const [
                DropdownMenuItem(value: 'center', child: Text('Center')),
                DropdownMenuItem(value: 'top', child: Text('Top')),
                DropdownMenuItem(value: 'bottom', child: Text('Bottom')),
              ],
              onChanged: (value) {
                if (value != null) {
                  _updatePageBuilderTheme('wallpaperPosition', value);
                }
              },
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _optionValue(theme['wallpaperFit'], const [
                'cover',
                'contain',
              ], 'cover'),
              decoration: const InputDecoration(labelText: 'Wallpaper fit'),
              items: const [
                DropdownMenuItem(value: 'cover', child: Text('Cover')),
                DropdownMenuItem(value: 'contain', child: Text('Contain')),
              ],
              onChanged: (value) {
                if (value != null) {
                  _updatePageBuilderTheme('wallpaperFit', value);
                }
              },
            ),
            const SizedBox(height: MobileSpacing.xs),
            Text('Wallpaper overlay · ${opacity.round()}%'),
            Slider(
              value: opacity,
              min: 0,
              max: 90,
              divisions: 9,
              label: '${opacity.round()}%',
              onChanged: (value) =>
                  _updatePageBuilderTheme('overlayOpacity', value.round()),
            ),
            const SizedBox(height: MobileSpacing.md),
            Text(
              'Sections and blocks',
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: MobileSpacing.xxs),
            const Text(
              'Open a section to edit its blocks, images, and customer-facing content.',
            ),
            const SizedBox(height: MobileSpacing.xxsPlus),
            for (final section in sections) _pageBuilderSectionEditor(section),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: sections.length >= 20
                    ? null
                    : _addPageBuilderSection,
                icon: const Icon(Icons.add),
                label: const Text('Add section'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Storefront setup'),
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _StorefrontError(message: _error!, onRetry: _load)
        : ListView(
            padding: const EdgeInsets.all(MobileSpacing.sectionTop),
            children: [
              const Text(
                'Edit the customer-facing storefront settings for this tenant.',
                style: TextStyle(
                  color: MobilePalette.alternateNeutralText,
                  height: MobileTypography.readableLineHeight,
                ),
              ),
              const SizedBox(height: MobileSpacing.fieldInset),
              for (final key in _editableFields)
                Padding(
                  padding: const EdgeInsets.only(bottom: MobileSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _controllers[key],
                        minLines:
                            const {
                              'description',
                              'openingHours',
                              'termsAndConditions',
                              'privacyPolicy',
                              'headerContent',
                              'footerContent',
                            }.contains(key)
                            ? 2
                            : 1,
                        maxLines:
                            const {
                              'description',
                              'openingHours',
                              'termsAndConditions',
                              'privacyPolicy',
                              'headerContent',
                              'footerContent',
                            }.contains(key)
                            ? 4
                            : 1,
                        onChanged:
                            const {
                              'logoUrl',
                              'bannerImageUrl',
                              'wallpaperUrl',
                            }.contains(key)
                            ? (_) => setState(() {})
                            : null,
                        decoration: InputDecoration(
                          labelText: _label(key),
                          helperText:
                              const {
                                'logoUrl',
                                'bannerImageUrl',
                                'wallpaperUrl',
                              }.contains(key)
                              ? 'Use an HTTPS image link or upload an image.'
                              : null,
                        ),
                      ),
                      if (const {
                        'logoUrl',
                        'bannerImageUrl',
                        'wallpaperUrl',
                      }.contains(key)) ...[
                        const SizedBox(height: MobileSpacing.xxsPlus),
                        OutlinedButton.icon(
                          onPressed: _uploadingImages.contains(key)
                              ? null
                              : () => _uploadStorefrontImage(key),
                          icon: _uploadingImages.contains(key)
                              ? const SizedBox(
                                  width: MobileSpacing.sectionTop,
                                  height: MobileSpacing.sectionTop,
                                  child: CircularProgressIndicator(
                                    strokeWidth:
                                        MobileLayout.progressStrokeWidth,
                                  ),
                                )
                              : const Icon(Icons.upload_outlined),
                          label: Text(
                            _uploadingImages.contains(key)
                                ? 'Uploading…'
                                : 'Upload ${_label(key).toLowerCase()}',
                          ),
                        ),
                        _imagePreview(_controllers[key]?.text),
                      ],
                    ],
                  ),
                ),
              _pageBuilderControls(),
              const SizedBox(height: MobileSpacing.sm),
              TextField(
                controller: _controllers.putIfAbsent(
                  'minOrderAmount',
                  () => TextEditingController(
                    text: (_settings['minOrderAmount'] ?? 0).toString(),
                  ),
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Minimum order amount',
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: _optionValue(
                  _settings['productHoverEffect'],
                  const ['none', 'lift', 'reveal', 'scale', 'glow'],
                  'lift',
                ),
                decoration: const InputDecoration(
                  labelText: 'Product hover effect',
                ),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('None')),
                  DropdownMenuItem(value: 'lift', child: Text('Lift')),
                  DropdownMenuItem(value: 'reveal', child: Text('Reveal')),
                  DropdownMenuItem(value: 'scale', child: Text('Scale')),
                  DropdownMenuItem(value: 'glow', child: Text('Glow')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _settings['productHoverEffect'] = value);
                  }
                },
              ),
              DropdownButtonFormField<String>(
                initialValue: _optionValue(
                  _settings['productTransition'],
                  const ['none', 'fast', 'smooth', 'slow'],
                  'smooth',
                ),
                decoration: const InputDecoration(
                  labelText: 'Product transition',
                ),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('None')),
                  DropdownMenuItem(value: 'fast', child: Text('Fast')),
                  DropdownMenuItem(value: 'smooth', child: Text('Smooth')),
                  DropdownMenuItem(value: 'slow', child: Text('Slow')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _settings['productTransition'] = value);
                  }
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pause online ordering'),
                value: _settings['orderingPaused'] == true,
                onChanged: (value) =>
                    setState(() => _settings['orderingPaused'] = value),
              ),
              const SizedBox(height: MobileSpacing.sm),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Saving…' : 'Save settings'),
              ),
            ],
          ),
  );
}

class _RecordsSection extends StatelessWidget {
  const _RecordsSection({
    required this.title,
    required this.records,
    required this.sectionKey,
    required this.busyAction,
    required this.onMemberAction,
    required this.onRevokeInvite,
  });

  final String title;
  final List<Map<String, dynamic>> records;
  final String sectionKey;
  final String? busyAction;
  final void Function(String, {required bool suspend}) onMemberAction;
  final ValueChanged<String> onRevokeInvite;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$title · ${records.length}',
            style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          if (records.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: MobileSpacing.xs),
              child: Text(
                'No records returned.',
                style: TextStyle(color: MobilePalette.mutedText),
              ),
            ),
          for (final record in records.take(12))
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                _recordName(record),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(_text(record, ['status']) ?? ''),
              children: [
                for (final field in record.entries)
                  if (field.value != null &&
                      field.value is! Map &&
                      field.value is! List)
                    _KeyValueLine(
                      label: field.key,
                      value: field.value.toString(),
                    ),
                if (sectionKey == 'Members')
                  TextButton(
                    onPressed: busyAction == null
                        ? () => onMemberAction(
                            _text(record, ['id']) ?? '',
                            suspend: _text(record, ['status']) != 'Suspended',
                          )
                        : null,
                    child: Text(
                      _text(record, ['status']) == 'Suspended'
                          ? 'Reactivate'
                          : 'Suspend',
                    ),
                  ),
                if (sectionKey == 'Invites')
                  TextButton(
                    onPressed: busyAction == null
                        ? () => onRevokeInvite(_text(record, ['id']) ?? '')
                        : null,
                    child: const Text('Revoke invitation'),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}

class _AccountSummary extends StatelessWidget {
  const _AccountSummary({required this.account});

  final Map<String, dynamic> account;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _accountLabel(account),
            style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.dense),
          Text(
            '${_text(account, ['entityType']) ?? 'Account'} · '
            '${_text(account, ['status']) ?? 'Unknown'}\n'
            '${_text(account, ['email']) ?? 'No email'}',
            style: const TextStyle(
              color: MobilePalette.alternateNeutralText,
              height: MobileTypography.bodyLineHeight,
            ),
          ),
        ],
      ),
    ),
  );
}

class _KeyValueLine extends StatelessWidget {
  const _KeyValueLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MobileSummaryRow(
    label: _label(label),
    value: SelectableText(value),
    labelStyle: const TextStyle(
      color: MobilePalette.mutedText,
      fontSize: MobileTypography.bodySmall,
    ),
  );
}

class _StorefrontEmpty extends StatelessWidget {
  const _StorefrontEmpty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.storefront_outlined,
            size: MobileIconSize.extraLarge,
            color: indigo,
          ),
          const SizedBox(height: MobileSpacing.buttonVertical),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

class _StorefrontError extends StatelessWidget {
  const _StorefrontError({required this.message, required this.onRetry});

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
          const SizedBox(height: MobileSpacing.xs),
          const Text('Storefront data could not be loaded.'),
          const SizedBox(height: MobileSpacing.xxs),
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

String _accountLabel(Map<String, dynamic> account) {
  if (_text(account, ['entityType']) == 'Team') {
    return _text(account, ['teamName']) ?? _text(account, ['email']) ?? 'Team';
  }
  final name = [
    _text(account, ['firstName']),
    _text(account, ['lastName']),
  ].whereType<String>().where((part) => part.isNotEmpty).join(' ');
  return name.isEmpty ? _text(account, ['email']) ?? 'Account' : name;
}

String _recordName(Map<String, dynamic> record) =>
    _text(record, ['name', 'title', 'email', 'memberName', 'orderNumber']) ??
    'Record';

String _label(String key) {
  final spaced = key.replaceAllMapped(
    RegExp(r'([a-z0-9])([A-Z])'),
    (match) => '${match[1]} ${match[2]}',
  );
  return spaced[0].toUpperCase() + spaced.substring(1);
}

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

String _dateOnly(String? value) =>
    value != null && value.length >= 10 ? value.substring(0, 10) : '';

String _weekdayLabel(DateTime date) =>
    const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][date.weekday - 1];

String _optionValue(dynamic value, List<String> options, String fallback) =>
    value is String && options.contains(value) ? value : fallback;

Map<String, dynamic> _normalizePageBuilder(
  dynamic value,
  Map<String, dynamic> settings,
) {
  final pageBuilder = _recordMap(value);
  final theme = _recordMap(pageBuilder['theme']);
  final sections = value is Map
      ? _asRecordMaps(pageBuilder['sections'])
      : [
          {
            'id': 'mobile-default-welcome',
            'name': 'Welcome',
            'visible': true,
            'blocks': [
              {
                'id': 'mobile-default-hero',
                'type': 'hero',
                'column': 0,
                'row': 0,
                'columnSpan': 12,
                'rowSpan': 5,
                'title': 'Welcome to our store',
                'text':
                    'A good place to introduce what makes your food special.',
                'imageUrl': null,
                'buttonLabel': 'Browse the menu',
                'buttonUrl': '#menu',
                'productCategory': null,
                'contentLayout': 'grid',
                'columns': 1,
                'hoverEffect': 'lift',
                'backgroundColor': null,
                'textColor': null,
                'alignment': 'left',
                'borderRadius': 16,
              },
            ],
          },
          {
            'id': 'mobile-default-menu',
            'name': 'Menu',
            'visible': true,
            'blocks': [
              {
                'id': 'mobile-default-menu-block',
                'type': 'menu',
                'column': 0,
                'row': 0,
                'columnSpan': 12,
                'rowSpan': 8,
                'title': 'Popular today',
                'text': null,
                'imageUrl': null,
                'buttonLabel': null,
                'buttonUrl': null,
                'productCategory': null,
                'contentLayout': 'grid',
                'columns': 3,
                'hoverEffect': 'lift',
                'backgroundColor': null,
                'textColor': null,
                'alignment': 'left',
                'borderRadius': 16,
              },
            ],
          },
        ];
  return {
    ...pageBuilder,
    'version': 1,
    'sections': sections,
    'theme': {
      'backgroundColor': '#f7f5f0',
      'wallpaperPosition': 'center',
      'wallpaperFit': 'cover',
      'overlayOpacity': 18,
      'fontFamily': 'sans',
      'contentWidth': '1200px',
      ...theme,
      'primaryColor':
          settings['primaryColor'] ?? theme['primaryColor'] ?? '#2563eb',
      'backgroundImageUrl':
          settings['wallpaperUrl'] ?? theme['backgroundImageUrl'],
    },
  };
}

Map<String, dynamic> _recordMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};

Future<List<Map<String, dynamic>>> _loadStorefrontAccounts(
  String tenant,
) async {
  const pageSize = 100;
  final accounts = <Map<String, dynamic>>[];
  var page = 1;
  while (true) {
    final payload = await hospitalityApi.getJson(
      'storefront/admin/accounts',
      principal: ApiPrincipal.tenant,
      tenant: tenant,
      query: {'page': '$page', 'pageSize': '$pageSize'},
    );
    if (payload is List) {
      return payload
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }
    if (payload is! Map || payload['items'] is! List) {
      throw const ApiFailure('The storefront account response is invalid.');
    }
    final rows = (payload['items'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    accounts.addAll(rows);
    final totalCount = payload['totalCount'];
    if (rows.isEmpty ||
        rows.length < pageSize ||
        (totalCount is num && accounts.length >= totalCount)) {
      return accounts;
    }
    page++;
  }
}

List<Map<String, dynamic>> _asRecordMaps(dynamic value) {
  if (value is! List) return [];
  return value
      .whereType<Map>()
      .map((record) => Map<String, dynamic>.from(record))
      .toList();
}
