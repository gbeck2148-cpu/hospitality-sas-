import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';

class UserAccessScreen extends StatefulWidget {
  const UserAccessScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<UserAccessScreen> createState() => _UserAccessScreenState();
}

class _UserAccessScreenState extends State<UserAccessScreen> {
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _staff = [];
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
      final values = await Future.wait([
        hospitalityApi.getRows(
          'auth/users',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'staff-members?page=1&pageSize=100',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _users = values[0];
        _staff = values[1];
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

  Future<void> _changeRole(Map<String, dynamic> user) async {
    final id = _text(user, ['id']);
    if (id == null) return;
    final currentRole = _text(user, ['role']) ?? 'Staff';
    final role = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final option in ['Owner', 'Manager', 'Staff'])
              ListTile(
                title: Text(option),
                trailing: option == currentRole
                    ? const Icon(Icons.check, color: indigo)
                    : null,
                onTap: () => Navigator.pop(context, option),
              ),
          ],
        ),
      ),
    );
    if (role == null || role == currentRole || !mounted) return;
    await _runUserAction(id, () async {
      await hospitalityApi.postJson(
        'auth/users/$id/role',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'newRole': role},
      );
      return 'Account role updated to $role.';
    });
  }

  Future<void> _linkStaff(Map<String, dynamic> user) async {
    final userId = _text(user, ['id']);
    if (userId == null) return;
    final staff = _staff
        .where(
          (member) =>
              _text(member, ['employmentStatus']) == 'Active' &&
              _text(member, ['id']) != null,
        )
        .toList();
    final current = _text(user, ['staffMemberId']);
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Link staff profile'),
        content: DropdownButtonFormField<String>(
          initialValue: current ?? '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Staff profile'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Not linked')),
            for (final member in staff)
              if (_text(member, ['id']) case final id?)
                DropdownMenuItem(value: id, child: Text(_staffName(member))),
          ],
          onChanged: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    await _runUserAction(userId, () async {
      await hospitalityApi.putJson(
        'auth/users/$userId/staff-member',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'staffMemberId': selected.isEmpty ? null : selected},
      );
      return selected.isEmpty
          ? 'Staff profile unlinked.'
          : 'Staff profile linked.';
    });
  }

  Future<void> _inviteUser() async {
    final email = TextEditingController();
    var staffMemberId = '';
    final invitation = await showDialog<(String, String)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Invite account'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: staffMemberId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Staff profile (optional)',
                ),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Not linked')),
                  for (final member in _staff)
                    if (_text(member, ['id']) case final id?)
                      DropdownMenuItem(
                        value: id,
                        child: Text(_staffName(member)),
                      ),
                ],
                onChanged: (value) =>
                    setDialogState(() => staffMemberId = value ?? ''),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, (email.text.trim(), staffMemberId)),
              child: const Text('Send invitation'),
            ),
          ],
        ),
      ),
    );
    final address = invitation?.$1 ?? '';
    email.dispose();
    if (address.isEmpty || !mounted) return;
    try {
      await hospitalityApi.postJson(
        'auth/users',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'email': address,
          if (invitation!.$2.isNotEmpty) 'staffMemberId': invitation.$2,
        },
      );
      if (!mounted) return;
      _showMessage('Invitation sent to $address.');
      await _load();
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    }
  }

  Future<void> _runUserAction(
    String id,
    Future<String> Function() action,
  ) async {
    setState(() => _busyId = id);
    try {
      final message = await action();
      if (mounted) _showMessage(message);
      await _load();
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  String _staffName(Map<String, dynamic> member) =>
      '${_text(member, ['firstName']) ?? ''} '
              '${_text(member, ['lastName']) ?? ''}'
          .trim();

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('User access'),
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _AdminError(message: _error!, onRetry: _load)
        : _users.isEmpty
        ? const _AdminEmpty(message: 'No tenant accounts are available.')
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount: _users.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final user = _users[index];
                final id = _text(user, ['id']);
                final email = _text(user, ['email']) ?? 'Account';
                return Card(
                  child: ExpansionTile(
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xFFEDF1FF),
                      child: Text(
                        email.characters.first.toUpperCase(),
                        style: const TextStyle(
                          color: indigo,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    title: Text(
                      email,
                      style: const TextStyle(
                        color: enamel,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      '${_text(user, ['role']) ?? 'Staff'} · '
                      '${user['isActive'] == true ? 'Active' : 'Inactive'}',
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    children: [
                      _AdminKeyValue(
                        label: 'Staff profile',
                        value: _text(user, ['staffMemberId']) ?? 'Not linked',
                      ),
                      _AdminKeyValue(
                        label: 'Job roles',
                        value: (user['jobRoles'] is List)
                            ? (user['jobRoles'] as List).join(', ')
                            : 'None',
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: id == null || _busyId == id
                                ? null
                                : () => _linkStaff(user),
                            child: const Text('Link staff profile'),
                          ),
                          FilledButton.tonal(
                            onPressed: id == null || _busyId == id
                                ? null
                                : () => _changeRole(user),
                            child: const Text('Change role'),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _inviteUser,
      icon: const Icon(Icons.person_add_alt),
      label: const Text('Invite account'),
    ),
  );
}

class TaxRatesScreen extends StatefulWidget {
  const TaxRatesScreen({
    super.key,
    required this.session,
    required this.venueId,
  });

  final MobileSession session;
  final String? venueId;

  @override
  State<TaxRatesScreen> createState() => _TaxRatesScreenState();
}

class _TaxRatesScreenState extends State<TaxRatesScreen> {
  List<Map<String, dynamic>> _rates = [];
  bool _loading = true;
  String? _error;
  bool _saving = false;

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
      final rows = await hospitalityApi.getRows(
        'tax-rates',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: widget.venueId == null ? const {} : {'venueId': widget.venueId!},
      );
      if (!mounted) return;
      setState(() {
        _rates = rows;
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

  Future<void> _editRate(Map<String, dynamic>? rate) async {
    if (widget.venueId == null) {
      _message('Select a venue before configuring tax rates.');
      return;
    }
    final category = TextEditingController(
      text: _text(rate, ['category']) ?? '',
    );
    final percentage = TextEditingController(
      text: (rate?['ratePercentage'] ?? '').toString(),
    );
    final result = await showDialog<(String, double)>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(rate == null ? 'Add tax rate' : 'Edit tax rate'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: category,
              decoration: const InputDecoration(
                labelText: 'Category',
                helperText: 'Leave blank for the default rate.',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: percentage,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Rate percentage',
                suffixText: '%',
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
            onPressed: () {
              final value = double.tryParse(percentage.text.trim());
              if (value == null || value < 0 || value > 100) return;
              Navigator.pop(context, (category.text.trim(), value));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    category.dispose();
    percentage.dispose();
    if (result == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final id = _text(rate, ['id']);
      if (id == null) {
        await hospitalityApi.postJson(
          'tax-rates',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': widget.venueId!},
          body: {
            'category': result.$1.isEmpty ? null : result.$1,
            'ratePercentage': result.$2,
          },
        );
      } else {
        await hospitalityApi.putJson(
          'tax-rates/$id',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {'ratePercentage': result.$2},
        );
      }
      if (mounted) _message('Tax rate saved.');
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deactivate(Map<String, dynamic> rate) async {
    final id = _text(rate, ['id']);
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deactivate tax rate?'),
        content: const Text('This rate will no longer be applied.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await hospitalityApi.deleteJson(
        'tax-rates/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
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
      title: const Text('Tax rates'),
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _AdminError(message: _error!, onRetry: _load)
        : widget.venueId == null
        ? const _AdminEmpty(
            message: 'Select a venue to view and manage its tax rates.',
          )
        : _rates.isEmpty
        ? const _AdminEmpty(message: 'No tax rates are configured here yet.')
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(14),
              children: [
                for (final rate in _rates)
                  Card(
                    child: ListTile(
                      title: Text(
                        _text(rate, ['category']) ?? 'Default rate',
                        style: const TextStyle(
                          color: enamel,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        '${rate['ratePercentage'] ?? '—'}% · '
                        '${rate['isActive'] == true ? 'Active' : 'Inactive'}',
                      ),
                      trailing: PopupMenuButton<String>(
                        enabled: !_saving,
                        onSelected: (action) {
                          if (action == 'edit') _editRate(rate);
                          if (action == 'deactivate') _deactivate(rate);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(
                            value: 'deactivate',
                            child: Text('Deactivate'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
    floatingActionButton: widget.venueId == null
        ? null
        : FloatingActionButton.extended(
            onPressed: _saving ? null : () => _editRate(null),
            icon: const Icon(Icons.add),
            label: const Text('Add tax rate'),
          ),
  );
}

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  Map<String, dynamic>? _profile;
  String? _error;
  bool _loading = true;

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
      final response = await hospitalityApi.getJson(
        'auth/me',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (response is! Map) {
        throw const ApiFailure('The profile response is invalid.');
      }
      if (!mounted) return;
      setState(() {
        _profile = Map<String, dynamic>.from(response);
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('My profile'),
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _AdminError(message: _error!, onRetry: _load)
        : ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const CircleAvatar(
                        radius: 30,
                        backgroundColor: Color(0xFFEDF1FF),
                        child: Icon(
                          Icons.account_circle_outlined,
                          color: indigo,
                          size: 38,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _text(_profile, ['email']) ?? widget.session.email,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: enamel,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${_text(_profile, ['role']) ?? 'Tenant user'} · ${widget.session.tenant}',
                        style: const TextStyle(color: Color(0xFF667085)),
                      ),
                      const Divider(height: 24),
                      for (final entry in _profile!.entries)
                        if (entry.value != null &&
                            entry.value is! Map &&
                            entry.value is! List)
                          _AdminKeyValue(
                            label: entry.key,
                            value: entry.value.toString(),
                          ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const _AdminEmpty(
                message:
                    'Profile photo upload is not yet available in the mobile client.',
              ),
            ],
          ),
  );
}

class IntegrationsScreen extends StatefulWidget {
  const IntegrationsScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<IntegrationsScreen> createState() => _IntegrationsScreenState();
}

class _IntegrationsScreenState extends State<IntegrationsScreen> {
  List<Map<String, dynamic>> _keys = [];
  List<Map<String, dynamic>> _webhooks = [];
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
      final results = await Future.wait([
        hospitalityApi.getRows(
          'api-keys',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'webhooks',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _keys = results[0];
        _webhooks = results[1];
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

  Future<void> _createApiKey() async {
    final values = await _askFields('Create API key', const [
      ('name', 'Name'),
      ('role', 'Role'),
    ]);
    if (values == null || !mounted) return;
    final role = values['role'] ?? '';
    if (!const ['Owner', 'Manager', 'Staff'].contains(role)) {
      _message('Choose Owner, Manager or Staff as the API key role.');
      return;
    }
    try {
      final result = await hospitalityApi.postJson(
        'api-keys',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'name': values['name'], 'role': role, 'expiresAt': null},
      );
      if (result is Map && result['key'] is String && mounted) {
        await _showSecret('API key created', result['key'] as String);
      }
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _createWebhook() async {
    final values = await _askFields('Create webhook', const [
      ('url', 'HTTPS endpoint URL'),
      ('eventTypes', 'Event types'),
    ]);
    if (values == null || !mounted) return;
    final uri = Uri.tryParse(values['url'] ?? '');
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      _message('Enter a valid HTTPS webhook URL.');
      return;
    }
    try {
      final result = await hospitalityApi.postJson(
        'webhooks',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: values,
      );
      if (result is Map && result['secret'] is String && mounted) {
        await _showSecret('Webhook secret', result['secret'] as String);
      }
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<Map<String, String>?> _askFields(
    String title,
    List<(String, String)> fields,
  ) async {
    final controllers = {
      for (final field in fields) field.$1: TextEditingController(),
    };
    try {
      final result = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final field in fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: controllers[field.$1],
                    decoration: InputDecoration(labelText: field.$2),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (result != true) return null;
      final values = {
        for (final field in fields)
          field.$1: controllers[field.$1]!.text.trim(),
      };
      if (values.values.any((value) => value.isEmpty)) {
        _message('Fill in every field.');
        return null;
      }
      return values;
    } finally {
      for (final controller in controllers.values) {
        controller.dispose();
      }
    }
  }

  Future<void> _showSecret(String title, String secret) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SelectableText(
        '$secret\n\nCopy and store this value now. It cannot be retrieved again.',
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );

  Future<void> _revokeKey(Map<String, dynamic> key) async {
    final id = _text(key, ['id']);
    if (id == null) return;
    await _run(id, () async {
      await hospitalityApi.postJson(
        'api-keys/$id/revoke',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
    });
  }

  Future<void> _deleteRecord(String id, {required bool apiKey}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete integration?'),
        content: const Text('This action cannot be undone.'),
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
    await _run(id, () async {
      await hospitalityApi.deleteJson(
        '${apiKey ? 'api-keys' : 'webhooks'}/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
    });
  }

  Future<void> _run(String id, Future<void> Function() request) async {
    setState(() => _busyId = id);
    try {
      await request();
      if (mounted) _message('Integration updated.');
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _busyId = null);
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
      title: const Text('Integrations'),
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _AdminError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(14),
              children: [
                _IntegrationList(
                  title: 'API keys',
                  items: _keys,
                  nameKeys: const ['name'],
                  trailingFor: (item) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (item['isActive'] == true)
                        IconButton(
                          tooltip: 'Revoke API key',
                          onPressed: _busyId == _text(item, ['id'])
                              ? null
                              : () => _revokeKey(item),
                          icon: const Icon(Icons.block_outlined),
                        ),
                      IconButton(
                        tooltip: 'Delete API key',
                        onPressed: _busyId == _text(item, ['id'])
                            ? null
                            : () => _deleteRecord(
                                _text(item, ['id']) ?? '',
                                apiKey: true,
                              ),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _createApiKey,
                    icon: const Icon(Icons.key_outlined),
                    label: const Text('Create API key'),
                  ),
                ),
                const SizedBox(height: 16),
                _IntegrationList(
                  title: 'Webhooks',
                  items: _webhooks,
                  nameKeys: const ['url'],
                  trailingFor: (item) => IconButton(
                    tooltip: 'Delete webhook',
                    onPressed: _busyId == _text(item, ['id'])
                        ? null
                        : () => _deleteRecord(
                            _text(item, ['id']) ?? '',
                            apiKey: false,
                          ),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _createWebhook,
                    icon: const Icon(Icons.add_link),
                    label: const Text('Create webhook'),
                  ),
                ),
                const SizedBox(height: 10),
                const _AdminEmpty(
                  message:
                      'Payment account balance, payouts and template management are not available in this integrations screen yet.',
                ),
              ],
            ),
          ),
  );
}

class _IntegrationList extends StatelessWidget {
  const _IntegrationList({
    required this.title,
    required this.items,
    required this.nameKeys,
    required this.trailingFor,
  });

  final String title;
  final List<Map<String, dynamic>> items;
  final List<String> nameKeys;
  final Widget Function(Map<String, dynamic>) trailingFor;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$title · ${items.length}',
            style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No integrations configured.',
                style: TextStyle(color: Color(0xFF667085)),
              ),
            ),
          for (final item in items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_text(item, nameKeys) ?? 'Integration'),
              subtitle: Text(
                [
                  _text(item, ['role', 'eventTypes']),
                  item['isActive'] == null
                      ? null
                      : item['isActive'] == true
                      ? 'Active'
                      : 'Inactive',
                ].whereType<String>().join(' · '),
              ),
              trailing: trailingFor(item),
            ),
        ],
      ),
    ),
  );
}

class _AdminError extends StatelessWidget {
  const _AdminError({required this.message, required this.onRetry});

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
          const Text('This workspace could not be loaded.'),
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

class _AdminEmpty extends StatelessWidget {
  const _AdminEmpty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFF0F3F8),
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: line),
    ),
    child: Text(message, style: const TextStyle(color: ink, height: 1.4)),
  );
}

class _AdminKeyValue extends StatelessWidget {
  const _AdminKeyValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            _humanLabel(label),
            style: const TextStyle(color: Color(0xFF667085), fontSize: 12),
          ),
        ),
        Expanded(child: SelectableText(value)),
      ],
    ),
  );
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

String _humanLabel(String key) {
  final words = key.replaceAllMapped(
    RegExp(r'([a-z0-9])([A-Z])'),
    (match) => '${match[1]} ${match[2]}',
  );
  return words[0].toUpperCase() + words.substring(1);
}
