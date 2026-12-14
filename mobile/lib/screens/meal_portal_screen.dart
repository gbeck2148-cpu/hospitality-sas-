import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class MealPortalMemberScreen extends StatefulWidget {
  const MealPortalMemberScreen({super.key, this.initialToken, this.api});

  final String? initialToken;
  final HospitalityApi? api;

  @override
  State<MealPortalMemberScreen> createState() => _MealPortalMemberScreenState();
}

class MealPortalAdminScreen extends StatefulWidget {
  const MealPortalAdminScreen({super.key, this.initialToken, this.api});

  final String? initialToken;
  final HospitalityApi? api;

  @override
  State<MealPortalAdminScreen> createState() => _MealPortalAdminScreenState();
}

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<Map<String, dynamic>> _rows(dynamic value) => value is List
    ? value
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList()
    : <Map<String, dynamic>>[];

String _text(Map? map, List<String> keys, [String fallback = '']) {
  if (map == null) return fallback;
  for (final key in keys) {
    final value = map[key];
    if (value != null) return value.toString();
  }
  return fallback;
}

String _dateOnly(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

Map<String, String> _memberHeaders(String token) => {
  'X-Meal-Portal-Token': token,
};

Map<String, String> _adminHeaders(String token) => {
  'X-Entity-Admin-Token': token,
};

class _MealPortalMemberScreenState extends State<MealPortalMemberScreen> {
  late final HospitalityApi _api = widget.api ?? hospitalityApi;
  late final TextEditingController _token = TextEditingController(
    text: widget.initialToken ?? '',
  );
  final TextEditingController _code = TextEditingController();
  Map<String, dynamic>? _context;
  List<Map<String, dynamic>> _members = [];
  Map<String, dynamic>? _selectedMember;
  String? _challengeId;
  String? _authToken;
  String? _channel;
  bool _loading = false;
  String? _error;
  int _tab = 0;
  DateTime _date = DateTime.now();
  List<Map<String, dynamic>> _schedules = [];
  List<Map<String, dynamic>> _orders = [];
  Map<String, dynamic>? _preferences;
  final Map<String, int> _quantities = {};

  @override
  void initState() {
    super.initState();
    if (_token.text.trim().isNotEmpty) _validateLink();
  }

  @override
  void dispose() {
    _token.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _validateLink() async {
    setState(() {
      _loading = true;
      _error = null;
      _context = null;
      _authToken = null;
    });
    try {
      final result = await _api.getJson(
        'meal-portal/validate',
        principal: ApiPrincipal.tenant,
        tenant: '',
        query: {'token': _token.text.trim()},
        authenticated: false,
      );
      if (!mounted) return;
      final map = _map(result);
      setState(() {
        _context = map;
        _members = _rows(map['members']);
        _selectedMember = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _requestCode() async {
    final memberId = _text(_selectedMember, ['id']);
    if (memberId.isEmpty) {
      setState(() => _error = 'Select a member.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _code.clear();
    });
    try {
      final result = await _api.postJson(
        'meal-portal/request-code',
        principal: ApiPrincipal.tenant,
        tenant: '',
        authenticated: false,
        body: {
          'token': _token.text.trim(),
          'memberId': memberId,
          'channel': _channel,
        },
      );
      if (!mounted) return;
      final map = _map(result);
      setState(() {
        _challengeId = _text(map, ['challengeId']);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _verifyCode() async {
    if (_challengeId == null || _code.text.trim().isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _api.postJson(
        'meal-portal/verify-code',
        principal: ApiPrincipal.tenant,
        tenant: '',
        authenticated: false,
        body: {'challengeId': _challengeId, 'code': _code.text.trim()},
      );
      if (!mounted) return;
      final map = _map(result);
      setState(() {
        _authToken = _text(map, ['authenticationToken']);
        _loading = false;
      });
      if (_authToken != null && _authToken!.isNotEmpty) {
        await Future.wait([
          _loadSchedules(),
          _loadOrders(),
          _loadPreferences(),
        ]);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Map<String, String> get _authHeaders =>
      _authToken == null ? const {} : _memberHeaders(_authToken!);

  Future<void> _loadSchedules() async {
    if (_context == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _api.getJson(
        'meal-portal/schedules',
        principal: ApiPrincipal.tenant,
        tenant: '',
        authenticated: false,
        extraHeaders: _authHeaders,
        query: {'token': _token.text.trim(), 'date': _dateOnly(_date)},
      );
      if (!mounted) return;
      setState(() {
        _schedules = _rows(result);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _loadOrders() async {
    if (_authToken == null) return;
    try {
      final result = await _api.getJson(
        'meal-portal/my-orders',
        principal: ApiPrincipal.tenant,
        tenant: '',
        authenticated: false,
        extraHeaders: _authHeaders,
        query: {'token': _token.text.trim()},
      );
      if (!mounted) return;
      setState(() => _orders = _rows(result));
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  Future<void> _loadPreferences() async {
    if (_authToken == null) return;
    try {
      final result = await _api.getJson(
        'meal-portal/preferences',
        principal: ApiPrincipal.tenant,
        tenant: '',
        authenticated: false,
        extraHeaders: _authHeaders,
        query: {'token': _token.text.trim()},
      );
      if (!mounted) return;
      setState(() => _preferences = _map(result));
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  Future<void> _placeOrder(Map<String, dynamic> schedule) async {
    if (_authToken == null || _selectedMember == null) return;
    final selections = <Map<String, dynamic>>[];
    for (final item in _rows(schedule['menuItems'])) {
      final key = _text(item, ['name']);
      final quantity = _quantities[key] ?? 0;
      if (quantity > 0) {
        selections.add({
          'mealDate': _dateOnly(_date),
          'mealType': _text(schedule, ['mealType']),
          'menuItemName': key,
          'menuItemId': item['menuItemId'],
          'quantity': quantity,
          'preferences': _preferences,
        });
      }
    }
    if (selections.isEmpty) {
      setState(() => _error = 'Choose at least one meal item.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _api.postJson(
        'meal-portal/orders',
        principal: ApiPrincipal.tenant,
        tenant: '',
        authenticated: false,
        extraHeaders: _authHeaders,
        body: {
          'token': _token.text.trim(),
          'authenticationToken': _authToken,
          'memberId': _text(_selectedMember, ['id']),
          'selections': selections,
        },
      );
      if (!mounted) return;
      setState(() => _loading = false);
      await _loadOrders();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Meal order submitted')));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _savePreferences() async {
    if (_authToken == null || _selectedMember == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _api.putJson(
        'meal-portal/preferences',
        principal: ApiPrincipal.tenant,
        tenant: '',
        extraHeaders: _authHeaders,
        body: {
          'token': _token.text.trim(),
          'authenticationToken': _authToken,
          'memberId': _text(_selectedMember, ['id']),
          ...?_preferences,
        },
      );
      if (!mounted) return;
      setState(() {
        _preferences = _map(result);
        _loading = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Preferences saved')));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Meal Portal')),
      body: _context == null
          ? _linkView()
          : _authToken == null
          ? _otpView()
          : _portalView(),
    );
  }

  Widget _linkView() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.md),
    children: [
      if (_error != null)
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      TextField(
        key: const Key('member-link-token'),
        controller: _token,
        decoration: const InputDecoration(
          labelText: 'Member access link token',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: MobileSpacing.sm),
      FilledButton(
        onPressed: _loading ? null : _validateLink,
        child: Text(_loading ? 'Validating...' : 'Validate link'),
      ),
    ],
  );

  Widget _otpView() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.md),
    children: [
      Text(
        _text(_context, ['entityName'], 'Meal portal'),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: MobileSpacing.sm),
      DropdownButtonFormField<Map<String, dynamic>>(
        initialValue: _selectedMember,
        decoration: const InputDecoration(
          labelText: 'Member',
          border: OutlineInputBorder(),
        ),
        items: _members
            .map(
              (member) => DropdownMenuItem(
                value: member,
                child: Text(
                  '${_text(member, ['firstName'])} ${_text(member, ['lastName'])}',
                ),
              ),
            )
            .toList(),
        onChanged: (value) => setState(() => _selectedMember = value),
      ),
      const SizedBox(height: MobileSpacing.sm),
      DropdownButtonFormField<String>(
        initialValue: _channel,
        decoration: const InputDecoration(labelText: 'Verification channel'),
        items: const [
          DropdownMenuItem(value: 'email', child: Text('Email')),
          DropdownMenuItem(value: 'phone', child: Text('Phone')),
        ],
        onChanged: (value) => setState(() => _channel = value),
      ),
      const SizedBox(height: MobileSpacing.sm),
      FilledButton(
        onPressed: _loading || _channel == null || _selectedMember == null
            ? null
            : _requestCode,
        child: const Text('Send verification code'),
      ),
      if (_challengeId != null) ...[
        const SizedBox(height: MobileSpacing.md),
        TextField(
          key: const Key('member-otp-code'),
          controller: _code,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Six-digit code',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: MobileSpacing.sm),
        FilledButton(
          onPressed: _loading ? null : _verifyCode,
          child: const Text('Verify code'),
        ),
      ],
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: MobileSpacing.sm),
          child: Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ],
  );

  Widget _portalView() => Column(
    children: [
      if (_error != null)
        MaterialBanner(
          content: Text(_error!),
          actions: [
            TextButton(
              onPressed: () => setState(() => _error = null),
              child: const Text('Dismiss'),
            ),
          ],
        ),
      Expanded(
        child: IndexedStack(
          index: _tab,
          children: [_availableView(), _preferencesView(), _historyView()],
        ),
      ),
      NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.restaurant), label: 'Meals'),
          NavigationDestination(icon: Icon(Icons.tune), label: 'Preferences'),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
        ],
      ),
    ],
  );

  Widget _availableView() => RefreshIndicator(
    onRefresh: _loadSchedules,
    child: ListView(
      padding: const EdgeInsets.all(MobileSpacing.md),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Available meals',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            TextButton(
              onPressed: () async {
                final date = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime.now().subtract(const Duration(days: 1)),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (date != null) {
                  setState(() => _date = date);
                  await _loadSchedules();
                }
              },
              child: Text(_dateOnly(_date)),
            ),
          ],
        ),
        if (_loading) const LinearProgressIndicator(),
        ..._schedules.map(
          (schedule) => Card(
            child: Padding(
              padding: const EdgeInsets.all(MobileSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _text(schedule, ['name'], 'Meal schedule'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(_text(schedule, ['mealType'])),
                  ..._rows(schedule['menuItems']).map((item) {
                    final name = _text(item, ['name']);
                    final quantity = _quantities[name] ?? 0;
                    return Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$name — ${item['price'] ?? ''} ${_text(schedule, ['currencyCode'])}',
                          ),
                        ),
                        IconButton(
                          tooltip: 'Decrease',
                          onPressed: quantity == 0
                              ? null
                              : () => setState(
                                  () => _quantities[name] = quantity - 1,
                                ),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text('$quantity'),
                        IconButton(
                          tooltip: 'Increase',
                          onPressed: () =>
                              setState(() => _quantities[name] = quantity + 1),
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    );
                  }),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: _loading ? null : () => _placeOrder(schedule),
                      child: const Text('Place order'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _preferencesView() {
    final prefs = _preferences ?? <String, dynamic>{};
    Widget toggle(String key, String label) => SwitchListTile(
      title: Text(label),
      value: prefs[key] == true,
      onChanged: (value) => setState(() => prefs[key] = value),
    );
    final allergies = TextEditingController(text: _text(prefs, ['allergies']));
    final notes = TextEditingController(text: _text(prefs, ['notes']));
    return ListView(
      padding: const EdgeInsets.all(MobileSpacing.md),
      children: [
        toggle('isVegetarian', 'Vegetarian'),
        toggle('isVegan', 'Vegan'),
        toggle('isHalal', 'Halal'),
        toggle('noOnions', 'No onions'),
        toggle('noGarlic', 'No garlic'),
        toggle('noDairy', 'No dairy'),
        toggle('noGluten', 'No gluten'),
        toggle('noNuts', 'No nuts'),
        toggle('extraPortion', 'Extra portion'),
        TextField(
          controller: allergies,
          decoration: const InputDecoration(labelText: 'Allergies'),
          onChanged: (value) => prefs['allergies'] = value,
        ),
        TextField(
          controller: notes,
          decoration: const InputDecoration(labelText: 'Notes'),
          onChanged: (value) => prefs['notes'] = value,
        ),
        const SizedBox(height: MobileSpacing.sm),
        FilledButton(
          onPressed: _savePreferences,
          child: const Text('Save preferences'),
        ),
      ],
    );
  }

  Widget _historyView() => RefreshIndicator(
    onRefresh: _loadOrders,
    child: ListView(
      padding: const EdgeInsets.all(MobileSpacing.md),
      children: _orders
          .map(
            (order) => ListTile(
              title: Text(_text(order, ['menuItemName'], 'Meal')),
              subtitle: Text(
                '${_text(order, ['mealDate'])} · ${_text(order, ['mealType'])} · ${_text(order, ['status'])}',
              ),
              trailing: Text('${order['quantity'] ?? 1}'),
            ),
          )
          .toList(),
    ),
  );
}

class _MealPortalAdminScreenState extends State<MealPortalAdminScreen> {
  late final HospitalityApi _api = widget.api ?? hospitalityApi;
  late final TextEditingController _token = TextEditingController(
    text: widget.initialToken ?? '',
  );
  final TextEditingController _code = TextEditingController();
  Map<String, dynamic>? _info;
  Map<String, dynamic>? _dashboard;
  Map<String, dynamic>? _contract;
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _proposals = [];
  List<Map<String, dynamic>> _members = [];
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _links = [];
  List<Map<String, dynamic>> _ledger = [];
  List<Map<String, dynamic>> _topUps = [];
  List<Map<String, dynamic>> _partners = [];
  String? _challengeId;
  String? _authToken;
  String? _channel;
  bool _loading = false;
  String? _error;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    if (_token.text.trim().isNotEmpty) _validateLink();
  }

  @override
  void dispose() {
    _token.dispose();
    _code.dispose();
    super.dispose();
  }

  Map<String, String> get _authHeaders =>
      _authToken == null ? const {} : _adminHeaders(_authToken!);

  Future<void> _validateLink() async {
    setState(() {
      _loading = true;
      _error = null;
      _authToken = null;
      _info = null;
    });
    try {
      final result = await _api.getJson(
        'meal-portal/admin/validate',
        principal: ApiPrincipal.tenant,
        tenant: '',
        authenticated: false,
        query: {'token': _token.text.trim()},
      );
      if (!mounted) return;
      setState(() {
        _info = _map(result);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _requestCode() async {
    setState(() {
      _loading = true;
      _error = null;
      _code.clear();
    });
    try {
      final result = await _api.postJson(
        'meal-portal/admin/request-code',
        principal: ApiPrincipal.tenant,
        tenant: '',
        authenticated: false,
        body: {'token': _token.text.trim(), 'channel': _channel},
      );
      if (!mounted) return;
      setState(() {
        _challengeId = _text(_map(result), ['challengeId']);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _verifyCode() async {
    if (_challengeId == null || _code.text.trim().isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _api.postJson(
        'meal-portal/admin/verify-code',
        principal: ApiPrincipal.tenant,
        tenant: '',
        authenticated: false,
        body: {'challengeId': _challengeId, 'code': _code.text.trim()},
      );
      if (!mounted) return;
      setState(() {
        _authToken = _text(_map(result), ['authenticationToken']);
        _loading = false;
      });
      if (_authToken != null && _authToken!.isNotEmpty) await _refreshAll();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      _loadDashboard(),
      _loadContract(),
      _loadPlans(),
      _loadProposals(),
      _loadMembers(),
      _loadOrders(),
      _loadLinks(),
      _loadLedger(),
      _loadTopUps(),
      _loadPartners(),
    ]);
  }

  Future<dynamic> _adminGet(String path) => _api.getJson(
    path,
    principal: ApiPrincipal.tenant,
    tenant: '',
    authenticated: false,
    extraHeaders: _authHeaders,
    query: {'token': _token.text.trim()},
  );

  Future<void> _loadDashboard() async {
    try {
      final result = await _adminGet('meal-portal/admin/dashboard');
      if (!mounted) return;
      setState(() => _dashboard = _map(result));
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  Future<void> _loadContract() async {
    try {
      final result = await _adminGet('meal-portal/admin/contract');
      if (!mounted) return;
      setState(() => _contract = _map(result));
    } catch (_) {}
  }

  Future<void> _loadPlans() async {
    try {
      final result = await _adminGet('meal-portal/admin/plans');
      if (!mounted) return;
      setState(() => _plans = _rows(result));
    } catch (_) {}
  }

  Future<void> _loadProposals() async {
    try {
      final result = await _adminGet('meal-portal/admin/contract-proposals');
      if (!mounted) return;
      setState(() => _proposals = _rows(result));
    } catch (_) {}
  }

  Future<void> _loadMembers() async {
    try {
      final result = await _adminGet('meal-portal/admin/members');
      if (!mounted) return;
      setState(() => _members = _rows(result));
    } catch (_) {}
  }

  Future<void> _loadOrders() async {
    try {
      final result = await _adminGet('meal-portal/admin/orders');
      if (!mounted) return;
      setState(() => _orders = _rows(result));
    } catch (_) {}
  }

  Future<void> _loadLinks() async {
    try {
      final result = await _adminGet('meal-portal/admin/access-links');
      if (!mounted) return;
      setState(() => _links = _rows(result));
    } catch (_) {}
  }

  Future<void> _loadLedger() async {
    try {
      final result = await _adminGet('meal-portal/admin/ledger');
      if (!mounted) return;
      setState(() => _ledger = _rows(result));
    } catch (_) {}
  }

  Future<void> _loadTopUps() async {
    try {
      final result = await _adminGet('meal-portal/admin/top-ups');
      if (!mounted) return;
      setState(() => _topUps = _rows(result));
    } catch (_) {}
  }

  Future<void> _loadPartners() async {
    try {
      final result = await _adminGet('meal-portal/admin/collection-partners');
      if (!mounted) return;
      setState(() => _partners = _rows(result));
    } catch (_) {}
  }

  Future<void> _applyPlan(Map<String, dynamic> plan) async {
    try {
      await _api.putJson(
        'meal-portal/admin/contract?token=${Uri.encodeQueryComponent(_token.text.trim())}',
        principal: ApiPrincipal.tenant,
        tenant: '',
        extraHeaders: _authHeaders,
        body: {'contractMealPlanId': plan['id']},
      );
      await Future.wait([_loadContract(), _loadDashboard()]);
    } catch (error) {
      setState(() => _error = error.toString());
    }
  }

  Future<void> _createMember() async {
    final first = TextEditingController();
    final last = TextEditingController();
    final email = TextEditingController();
    final phone = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create member'),
        content: SizedBox(
          width: MobileLayout.dialogWidth(dialogContext),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: first,
                decoration: const InputDecoration(labelText: 'First name'),
              ),
              TextField(
                controller: last,
                decoration: const InputDecoration(labelText: 'Last name'),
              ),
              TextField(
                controller: email,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              TextField(
                controller: phone,
                decoration: const InputDecoration(labelText: 'Phone'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              await _api.postJson(
                'meal-portal/admin/members',
                principal: ApiPrincipal.tenant,
                tenant: '',
                authenticated: false,
                extraHeaders: _authHeaders,
                query: {'token': _token.text.trim()},
                body: {
                  'firstName': first.text.trim(),
                  'lastName': last.text.trim(),
                  'email': email.text.trim(),
                  'phone': phone.text.trim(),
                },
              );
              await _loadMembers();
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Future<void> _updateMember(Map<String, dynamic> member) async {
    final first = TextEditingController(text: _text(member, ['firstName']));
    final last = TextEditingController(text: _text(member, ['lastName']));
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Update member'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: first,
              decoration: const InputDecoration(labelText: 'First name'),
            ),
            TextField(
              controller: last,
              decoration: const InputDecoration(labelText: 'Last name'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              await _api.putJson(
                'meal-portal/admin/members/${member['id']}?token=${Uri.encodeQueryComponent(_token.text.trim())}',
                principal: ApiPrincipal.tenant,
                tenant: '',
                extraHeaders: _authHeaders,
                body: {
                  'firstName': first.text.trim(),
                  'lastName': last.text.trim(),
                },
              );
              await _loadMembers();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteMember(Map<String, dynamic> member) async {
    await _api.deleteJson(
      'meal-portal/admin/members/${member['id']}',
      principal: ApiPrincipal.tenant,
      tenant: '',
      extraHeaders: _authHeaders,
      query: {'token': _token.text.trim()},
    );
    await _loadMembers();
  }

  Future<void> _cancelOrder(Map<String, dynamic> order) async {
    await _api.postJson(
      'meal-portal/admin/orders/${order['id']}/cancel',
      principal: ApiPrincipal.tenant,
      tenant: '',
      authenticated: false,
      extraHeaders: _authHeaders,
      query: {'token': _token.text.trim()},
      body: const {'reason': 'Cancelled from entity admin portal'},
    );
    await _loadOrders();
  }

  Future<void> _createLink() async {
    final name = TextEditingController();
    final now = DateTime.now();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create ordering link'),
        content: TextField(
          controller: name,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              await _api.postJson(
                'meal-portal/admin/access-links',
                principal: ApiPrincipal.tenant,
                tenant: '',
                authenticated: false,
                extraHeaders: _authHeaders,
                query: {'token': _token.text.trim()},
                body: {
                  'name': name.text.trim(),
                  'validFrom': now.toUtc().toIso8601String(),
                  'validTo': now
                      .add(const Duration(days: 30))
                      .toUtc()
                      .toIso8601String(),
                },
              );
              await _loadLinks();
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Future<void> _deactivateLink(Map<String, dynamic> link) async {
    await _api.postJson(
      'meal-portal/admin/access-links/${link['id']}/deactivate',
      principal: ApiPrincipal.tenant,
      tenant: '',
      authenticated: false,
      extraHeaders: _authHeaders,
      query: {'token': _token.text.trim()},
      body: const {},
    );
    await _loadLinks();
  }

  Future<void> _createTopUp() async {
    final amount = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create top-up'),
        content: TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Amount'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              await _api.postJson(
                'meal-portal/admin/top-ups',
                principal: ApiPrincipal.tenant,
                tenant: '',
                authenticated: false,
                extraHeaders: _authHeaders,
                query: {'token': _token.text.trim()},
                body: {'amount': double.tryParse(amount.text.trim()) ?? 0},
              );
              await _loadTopUps();
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshTopUp(Map<String, dynamic> topUp) async {
    await _api.postJson(
      'meal-portal/admin/top-ups/${topUp['id']}/refresh',
      principal: ApiPrincipal.tenant,
      tenant: '',
      authenticated: false,
      extraHeaders: _authHeaders,
      query: {'token': _token.text.trim()},
      body: const {},
    );
    await _loadTopUps();
  }

  Future<void> _submitProposal() async {
    final name = TextEditingController();
    final currency = TextEditingController(
      text: _text(_contract, ['currency']),
    );
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Submit contract proposal'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Plan name'),
            ),
            TextField(
              controller: currency,
              decoration: const InputDecoration(labelText: 'Currency'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final contract = _contract ?? <String, dynamic>{};
              final entityType = _text(contract, ['entityType']).toUpperCase();
              final rawBillingMode = _text(contract, [
                'billingMode',
              ]).toUpperCase().replaceAll('_', '');
              final billingMode = switch (rawBillingMode) {
                'PREPAID' => 'PREPAID',
                'POSTPAID' => 'POSTPAID',
                'PAYASYOUEAT' => 'PAY_AS_YOU_EAT',
                _ => '',
              };
              final creditLimit = contract['creditLimit'];
              final allowanceAmount = contract['allowanceAmount'];
              final allowExcessCopay = contract['allowExcessCopay'];
              final cutoffHoursBefore = contract['cutoffHoursBefore'];
              final activeDays = _text(contract, ['activeDays']);
              if (name.text.trim().isEmpty ||
                  currency.text.trim().isEmpty ||
                  !const [
                    'CORPORATE',
                    'FAMILY',
                    'OTHER',
                  ].contains(entityType) ||
                  billingMode.isEmpty ||
                  creditLimit is! num ||
                  allowanceAmount is! num ||
                  allowExcessCopay is! bool ||
                  cutoffHoursBefore is! int ||
                  activeDays.isEmpty) {
                Navigator.pop(dialogContext);
                setState(
                  () => _error =
                      'Enter a plan name and currency, and ensure the current contract has complete terms.',
                );
                return;
              }
              Navigator.pop(dialogContext);
              await _api.postJson(
                'meal-portal/admin/contract-proposals',
                principal: ApiPrincipal.tenant,
                tenant: '',
                authenticated: false,
                extraHeaders: _authHeaders,
                query: {'token': _token.text.trim()},
                body: {
                  'name': name.text.trim(),
                  'description': null,
                  'entityType': entityType,
                  'billingMode': billingMode,
                  'creditLimit': creditLimit,
                  'currency': currency.text.trim(),
                  'allowanceAmount': allowanceAmount,
                  'allowancePeriod': contract['allowancePeriod'],
                  'allowExcessCopay': allowExcessCopay,
                  'cutoffHoursBefore': cutoffHoursBefore,
                  'mealTimesPerWeek': contract['mealTimesPerWeek'],
                  'mealTimesPerMonth': contract['mealTimesPerMonth'],
                  'activeDays': activeDays,
                },
              );
              await _loadProposals();
            },
            child: const Text('Submit'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Entity Admin Portal')),
      body: _info == null
          ? _adminLinkView()
          : _authToken == null
          ? _adminOtpView()
          : _adminPortalView(),
    );
  }

  Widget _adminLinkView() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.md),
    children: [
      if (_error != null)
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      TextField(
        key: const Key('admin-link-token'),
        controller: _token,
        decoration: const InputDecoration(
          labelText: 'Entity admin dashboard token',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: MobileSpacing.sm),
      FilledButton(
        onPressed: _loading ? null : _validateLink,
        child: Text(_loading ? 'Validating...' : 'Validate link'),
      ),
    ],
  );

  Widget _adminOtpView() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.md),
    children: [
      Text(
        _text(_info, ['entityName'], 'Entity admin'),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: MobileSpacing.sm),
      DropdownButtonFormField<String>(
        initialValue: _channel,
        decoration: const InputDecoration(labelText: 'Verification channel'),
        items: const [
          DropdownMenuItem(value: 'email', child: Text('Email')),
          DropdownMenuItem(value: 'phone', child: Text('Phone')),
        ],
        onChanged: (value) => setState(() => _channel = value),
      ),
      const SizedBox(height: MobileSpacing.sm),
      FilledButton(
        onPressed: _loading || _channel == null ? null : _requestCode,
        child: const Text('Send verification code'),
      ),
      if (_challengeId != null) ...[
        const SizedBox(height: MobileSpacing.md),
        TextField(
          key: const Key('admin-otp-code'),
          controller: _code,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Six-digit code',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: MobileSpacing.sm),
        FilledButton(
          onPressed: _loading ? null : _verifyCode,
          child: const Text('Verify code'),
        ),
      ],
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: MobileSpacing.sm),
          child: Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ],
  );

  Widget _adminPortalView() => Column(
    children: [
      if (_error != null)
        MaterialBanner(
          content: Text(_error!),
          actions: [
            TextButton(
              onPressed: () => setState(() => _error = null),
              child: const Text('Dismiss'),
            ),
          ],
        ),
      Expanded(
        child: IndexedStack(
          index: _tab,
          children: [
            _dashboardView(),
            _membersView(),
            _ordersView(),
            _contractView(),
            _linksLedgerView(),
            _topUpsView(),
          ],
        ),
      ),
      NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          NavigationDestination(icon: Icon(Icons.people), label: 'Members'),
          NavigationDestination(
            icon: Icon(Icons.receipt_long),
            label: 'Orders',
          ),
          NavigationDestination(
            icon: Icon(Icons.description),
            label: 'Contract',
          ),
          NavigationDestination(icon: Icon(Icons.link), label: 'Links'),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet),
            label: 'Top-ups',
          ),
        ],
      ),
    ],
  );

  Widget _dashboardView() => RefreshIndicator(
    onRefresh: _refreshAll,
    child: ListView(
      padding: const EdgeInsets.all(MobileSpacing.md),
      children: [
        Text(
          _text(_dashboard, ['entityName'], _text(_info, ['entityName'])),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (_dashboard?['summary'] is Map) ...[
          ...Map<String, dynamic>.from(_dashboard!['summary'] as Map).entries
              .take(12)
              .map(
                (entry) => ListTile(
                  title: Text(entry.key),
                  trailing: Text('${entry.value}'),
                ),
              ),
        ],
        const Text('Ledger'),
        ..._ledger
            .take(10)
            .map(
              (entry) => ListTile(
                title: Text(_text(entry, ['transactionType'], 'Ledger')),
                subtitle: Text(_text(entry, ['description'])),
                trailing: Text('${entry['amount']}'),
              ),
            ),
      ],
    ),
  );

  Widget _membersView() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.md),
    children: [
      FilledButton.icon(
        onPressed: _createMember,
        icon: const Icon(Icons.person_add),
        label: const Text('Create member'),
      ),
      ..._members.map(
        (member) => ListTile(
          title: Text(
            '${_text(member, ['firstName'])} ${_text(member, ['lastName'])}',
          ),
          subtitle: Text(
            '${_text(member, ['email'])} ${_text(member, ['phone'])}',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                onPressed: () => _updateMember(member),
                icon: const Icon(Icons.edit),
              ),
              IconButton(
                onPressed: () => _deleteMember(member),
                icon: const Icon(Icons.delete),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _ordersView() => RefreshIndicator(
    onRefresh: _loadOrders,
    child: ListView(
      padding: const EdgeInsets.all(MobileSpacing.md),
      children: _orders
          .map(
            (order) => ListTile(
              title: Text(
                '${_text(order, ['memberName'])} · ${_text(order, ['menuItemName'])}',
              ),
              subtitle: Text(
                '${_text(order, ['mealDate'])} · ${_text(order, ['status'])}',
              ),
              trailing: TextButton(
                onPressed: _text(order, ['status']) == 'CANCELLED'
                    ? null
                    : () => _cancelOrder(order),
                child: const Text('Cancel'),
              ),
            ),
          )
          .toList(),
    ),
  );

  Widget _contractView() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.md),
    children: [
      Text('Contract', style: Theme.of(context).textTheme.titleLarge),
      if (_contract != null)
        ..._contract!.entries.map(
          (entry) => ListTile(
            title: Text(entry.key),
            trailing: Text('${entry.value}'),
          ),
        ),
      const Divider(),
      Text('Available plans', style: Theme.of(context).textTheme.titleMedium),
      ..._plans.map(
        (plan) => ListTile(
          title: Text(_text(plan, ['name'])),
          subtitle: Text(_text(plan, ['billingMode'])),
          trailing: FilledButton(
            onPressed: () => _applyPlan(plan),
            child: const Text('Apply'),
          ),
        ),
      ),
      const Divider(),
      FilledButton(
        onPressed: _submitProposal,
        child: const Text('Submit custom proposal'),
      ),
      ..._proposals.map(
        (proposal) => ListTile(
          title: Text(
            _text(
              proposal['terms'] is Map
                  ? Map<String, dynamic>.from(proposal['terms'] as Map)
                  : null,
              ['name'],
              'Proposal',
            ),
          ),
          subtitle: Text(_text(proposal, ['status'])),
        ),
      ),
    ],
  );

  Widget _linksLedgerView() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.md),
    children: [
      Row(
        children: [
          Text(
            'Ordering links',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const Spacer(),
          FilledButton(onPressed: _createLink, child: const Text('Create')),
        ],
      ),
      ..._links.map(
        (link) => ListTile(
          title: Text(_text(link, ['name'], 'Ordering link')),
          subtitle: Text(
            '${_text(link, ['validFrom'])} to ${_text(link, ['validTo'])}',
          ),
          trailing: link['isActive'] == true
              ? TextButton(
                  onPressed: () => _deactivateLink(link),
                  child: const Text('Deactivate'),
                )
              : const Text('Inactive'),
        ),
      ),
      const Divider(),
      Text('Ledger', style: Theme.of(context).textTheme.titleMedium),
      ..._ledger.map(
        (entry) => ListTile(
          title: Text(_text(entry, ['transactionType'], 'Ledger')),
          subtitle: Text(_text(entry, ['description'])),
          trailing: Text('${entry['amount']}'),
        ),
      ),
    ],
  );

  Widget _topUpsView() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.md),
    children: [
      FilledButton.icon(
        onPressed: _createTopUp,
        icon: const Icon(Icons.add),
        label: const Text('Create top-up'),
      ),
      Text(
        'Collection partners',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      ..._partners.map(
        (partner) => ListTile(
          title: Text(
            _text(partner, ['name'], _text(partner, ['code'], 'Partner')),
          ),
          subtitle: Text(_text(partner, ['accountType'])),
        ),
      ),
      const Divider(),
      ..._topUps.map(
        (topUp) => ListTile(
          title: Text('${topUp['amount']} ${_text(topUp, ['currency'])}'),
          subtitle: Text(_text(topUp, ['status'])),
          trailing: IconButton(
            tooltip: 'Refresh',
            onPressed: () => _refreshTopUp(topUp),
            icon: const Icon(Icons.refresh),
          ),
        ),
      ),
    ],
  );
}
