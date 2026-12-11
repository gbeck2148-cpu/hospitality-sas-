import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';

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
          height: 54,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            children: [
              for (final status in _statuses)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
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
                    padding: const EdgeInsets.all(14),
                    itemCount: _registrations.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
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
                            16,
                            0,
                            16,
                            14,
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
                                spacing: 8,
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
      final accounts = await hospitalityApi.getRows(
        'storefront/admin/accounts',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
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
      final results = await Future.wait(
        entries.map(
          (entry) => hospitalityApi.getRows(
            entry.value,
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
          ),
        ),
      );
      if (!mounted) return;
      setState(() {
        _data.addEntries([
          for (var index = 0; index < entries.length; index++)
            MapEntry(entries[index].key, results[index]),
        ]);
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
              padding: const EdgeInsets.all(14),
              children: [
                Text(
                  'Customer accounts · ${_accounts.length}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: enamel,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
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
                  const SizedBox(height: 10),
                  _AccountSummary(account: _selected!),
                  for (final section in _data.entries) ...[
                    const SizedBox(height: 14),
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
                      padding: EdgeInsets.all(18),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                ] else
                  const Padding(
                    padding: EdgeInsets.only(top: 24),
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

class StorefrontSettingsScreen extends StatefulWidget {
  const StorefrontSettingsScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<StorefrontSettingsScreen> createState() =>
      _StorefrontSettingsScreenState();
}

class _StorefrontSettingsScreenState extends State<StorefrontSettingsScreen> {
  static const _editableFields = {
    'shopName',
    'storefrontSlug',
    'tagline',
    'description',
    'contactPhone',
    'contactEmail',
    'address',
    'openingHours',
    'pausedMessage',
    'termsAndConditions',
    'privacyPolicy',
  };
  final Map<String, TextEditingController> _controllers = {};
  Map<String, dynamic> _settings = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;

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
      final settings = Map<String, dynamic>.from(result);
      for (final key in _editableFields) {
        _controllers[key]?.dispose();
        _controllers[key] = TextEditingController(
          text: settings[key]?.toString() ?? '',
        );
      }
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
    payload['minOrderAmount'] =
        double.tryParse(_controllers['minOrderAmount']?.text ?? '') ?? 0;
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
            padding: const EdgeInsets.all(18),
            children: [
              const Text(
                'Edit the customer-facing storefront settings for this tenant.',
                style: TextStyle(color: Color(0xFF58657A), height: 1.45),
              ),
              const SizedBox(height: 14),
              for (final key in _editableFields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextField(
                    controller: _controllers[key],
                    minLines:
                        const {
                          'description',
                          'openingHours',
                          'termsAndConditions',
                          'privacyPolicy',
                        }.contains(key)
                        ? 2
                        : 1,
                    maxLines:
                        const {
                          'description',
                          'openingHours',
                          'termsAndConditions',
                          'privacyPolicy',
                        }.contains(key)
                        ? 4
                        : 1,
                    decoration: InputDecoration(labelText: _label(key)),
                  ),
                ),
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
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pause online ordering'),
                value: _settings['orderingPaused'] == true,
                onChanged: (value) =>
                    setState(() => _settings['orderingPaused'] = value),
              ),
              const SizedBox(height: 12),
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
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$title · ${records.length}',
            style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          if (records.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'No records returned.',
                style: TextStyle(color: Color(0xFF667085)),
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
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _accountLabel(account),
            style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          Text(
            '${_text(account, ['entityType']) ?? 'Account'} · '
            '${_text(account, ['status']) ?? 'Unknown'}\n'
            '${_text(account, ['email']) ?? 'No email'}',
            style: const TextStyle(color: Color(0xFF58657A), height: 1.4),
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 115,
          child: Text(
            _label(label),
            style: const TextStyle(color: Color(0xFF667085), fontSize: 12),
          ),
        ),
        Expanded(child: SelectableText(value)),
      ],
    ),
  );
}

class _StorefrontEmpty extends StatelessWidget {
  const _StorefrontEmpty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.storefront_outlined, size: 34, color: indigo),
          const SizedBox(height: 10),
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
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.sync_problem_outlined, color: Color(0xFFB42318)),
          const SizedBox(height: 8),
          const Text('Storefront data could not be loaded.'),
          const SizedBox(height: 4),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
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
