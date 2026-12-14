import 'package:flutter/material.dart';

import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class DeliveryRiderScreen extends StatefulWidget {
  const DeliveryRiderScreen({super.key, HospitalityApi? api}) : _api = api;

  final HospitalityApi? _api;

  @override
  State<DeliveryRiderScreen> createState() => _DeliveryRiderScreenState();
}

class _DeliveryRiderScreenState extends State<DeliveryRiderScreen> {
  static const _principal = ApiPrincipal.rider;
  static const _scope = '';

  late final HospitalityApi _api = widget._api ?? HospitalityApi();
  final _loginFormKey = GlobalKey<FormState>();
  final _registrationFormKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _phoneController = TextEditingController();

  List<Map<String, dynamic>> _tenants = [];
  final Set<String> _selectedTenantIds = {};
  final Map<String, String> _locationCoordinates = {};
  Map<String, dynamic>? _dashboard;
  bool _isRegistering = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _success;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    await Future.wait([_loadTenants(), _restoreSession()]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadTenants() async {
    try {
      final payload = await _api.getJson(
        'riders/tenants',
        principal: _principal,
        tenant: _scope,
        authenticated: false,
      );
      final rows = payload is List
          ? payload
          : payload is Map && payload['items'] is List
          ? payload['items'] as List
          : const <dynamic>[];
      final tenants = rows
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      if (mounted) setState(() => _tenants = tenants);
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    }
  }

  Future<void> _restoreSession() async {
    try {
      final token = await _api.accessToken(_principal, _scope);
      if (token != null && token.isNotEmpty) await _loadDashboard();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    }
  }

  Future<void> _loadDashboard() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final payload = await _api.getJson(
        'riders/dashboard',
        principal: _principal,
        tenant: _scope,
      );
      if (payload is! Map) {
        throw const ApiFailure('The rider dashboard returned invalid data.');
      }
      if (!mounted) return;
      setState(() {
        _dashboard = Map<String, dynamic>.from(payload);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error);
        _loading = false;
      });
    }
  }

  Future<void> _authenticate() async {
    final form = _isRegistering ? _registrationFormKey : _loginFormKey;
    if (!(form.currentState?.validate() ?? false)) return;
    if (_isRegistering && _selectedTenantIds.isEmpty) {
      setState(() => _error = 'Choose at least one tenant to apply to.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
      _success = null;
    });
    try {
      final response = await _api.postJson(
        _isRegistering ? 'riders/register' : 'riders/login',
        principal: _principal,
        tenant: _scope,
        authenticated: false,
        body: _isRegistering
            ? {
                'firstName': _firstNameController.text.trim(),
                'lastName': _lastNameController.text.trim(),
                'email': _emailController.text.trim(),
                'phone': _phoneController.text.trim(),
                'password': _passwordController.text,
                'tenantIds': _selectedTenantIds.toList(),
              }
            : {
                'email': _emailController.text.trim(),
                'password': _passwordController.text,
              },
      );
      if (response is! Map) {
        throw const ApiFailure('The sign-in response returned invalid data.');
      }
      await _api.saveTokens(
        _principal,
        _scope,
        Map<String, dynamic>.from(response),
      );
      if (!mounted) return;
      setState(() {
        _success = _isRegistering
            ? 'Application submitted. Tenant approvals will appear here.'
            : null;
        _passwordController.clear();
      });
      await _loadDashboard();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _signOut() async {
    await _api.clearTokens(_principal, _scope);
    if (!mounted) return;
    setState(() {
      _dashboard = null;
      _error = null;
      _success = null;
      _passwordController.clear();
      _isRegistering = false;
    });
  }

  Future<void> _claim(Map<String, dynamic> delivery) => _runDeliveryAction(
    delivery,
    'Delivery claimed.',
    (id, tenantId) => _api.postJson(
      'riders/deliveries/$id/claim',
      principal: _principal,
      tenant: _scope,
      body: {'tenantId': tenantId},
    ),
  );

  Future<void> _updateStatus(Map<String, dynamic> delivery, String status) =>
      _runDeliveryAction(
        delivery,
        'Delivery updated to $status.',
        (id, tenantId) => _api.postJson(
          'riders/deliveries/$id/status',
          principal: _principal,
          tenant: _scope,
          body: {'tenantId': tenantId, 'status': status, 'driverNotes': null},
        ),
      );

  Future<void> _updateLocation(
    Map<String, dynamic> delivery,
    String latitudeText,
    String longitudeText,
  ) async {
    final latitude = double.tryParse(latitudeText.trim());
    final longitude = double.tryParse(longitudeText.trim());
    if (latitude == null ||
        longitude == null ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      setState(() => _error = 'Enter a valid latitude and longitude.');
      return;
    }
    await _runDeliveryAction(
      delivery,
      'Location updated.',
      (id, tenantId) => _api.postJson(
        'riders/deliveries/$id/location',
        principal: _principal,
        tenant: _scope,
        body: {
          'tenantId': tenantId,
          'latitude': latitude,
          'longitude': longitude,
        },
      ),
    );
  }

  Future<void> _runDeliveryAction(
    Map<String, dynamic> delivery,
    String successMessage,
    Future<dynamic> Function(String id, String tenantId) action,
  ) async {
    final id = _string(delivery['id']);
    final tenantId = _string(delivery['tenantId']);
    if (id.isEmpty || tenantId.isEmpty) {
      setState(() => _error = 'This delivery is missing its identifier.');
      return;
    }
    setState(() {
      _busyId = id;
      _error = null;
      _success = null;
    });
    try {
      await action(id, tenantId);
      if (!mounted) return;
      setState(() => _success = successMessage);
      await _loadDashboard();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _markNotificationRead(String id) async {
    setState(() {
      _busyId = id;
      _error = null;
    });
    try {
      await _api.postJson(
        'riders/notifications/$id/read',
        principal: _principal,
        tenant: _scope,
        body: const {},
      );
      await _loadDashboard();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Delivery partner'),
      actions: [
        if (_dashboard != null)
          IconButton(
            tooltip: 'Sign out',
            onPressed: _saving ? null : _signOut,
            icon: const Icon(Icons.logout),
          ),
      ],
    ),
    body: _loading && _dashboard == null
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _dashboard == null ? _loadTenants : _loadDashboard,
            child: ListView(
              padding: const EdgeInsets.all(MobileSpacing.md),
              children: [
                if (_error != null)
                  _MessageBanner(message: _error!, isError: true),
                if (_success != null)
                  _MessageBanner(message: _success!, isError: false),
                if (_dashboard == null) _buildAuth(),
                if (_dashboard != null) _buildDashboard(),
              ],
            ),
          ),
  );

  Widget _buildAuth() => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Manage your delivery trips',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: MobileSpacing.xs),
          Text(
            'Sign in or apply to partner with hospitality businesses.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: MobileSpacing.lg),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Sign in')),
              ButtonSegment(value: true, label: Text('Register')),
            ],
            selected: {_isRegistering},
            onSelectionChanged: _saving
                ? null
                : (selection) => setState(() {
                    _isRegistering = selection.first;
                    _error = null;
                  }),
          ),
          const SizedBox(height: MobileSpacing.md),
          Form(
            key: _isRegistering ? _registrationFormKey : _loginFormKey,
            child: Column(
              children: [
                if (_isRegistering) ...[
                  TextFormField(
                    key: const ValueKey('rider-first-name'),
                    controller: _firstNameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'First name'),
                    validator: _required,
                  ),
                  const SizedBox(height: MobileSpacing.sm),
                  TextFormField(
                    key: const ValueKey('rider-last-name'),
                    controller: _lastNameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Last name'),
                    validator: _required,
                  ),
                  const SizedBox(height: MobileSpacing.sm),
                  TextFormField(
                    key: const ValueKey('rider-phone'),
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Phone'),
                    validator: _required,
                  ),
                  const SizedBox(height: MobileSpacing.sm),
                ],
                TextFormField(
                  key: const ValueKey('rider-email'),
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(labelText: 'Email'),
                  validator: (value) {
                    final email = value?.trim() ?? '';
                    if (email.isEmpty || !email.contains('@')) {
                      return 'Enter a valid email address.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: MobileSpacing.sm),
                TextFormField(
                  key: const ValueKey('rider-password'),
                  controller: _passwordController,
                  obscureText: true,
                  autofillHints: [
                    _isRegistering
                        ? AutofillHints.newPassword
                        : AutofillHints.password,
                  ],
                  decoration: const InputDecoration(labelText: 'Password'),
                  validator: (value) {
                    final password = value ?? '';
                    if (password.isEmpty) return 'Enter your password.';
                    if (_isRegistering && password.length < 10) {
                      return 'Use at least 10 characters.';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
          if (_isRegistering) ...[
            const SizedBox(height: MobileSpacing.lg),
            Text(
              'Choose tenants to apply to',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: MobileSpacing.xxs),
            Text(
              'Each selected tenant reviews its own application. Choose up to 20.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: MobileSpacing.xs),
            if (_tenants.isEmpty)
              const Text('No active tenants are currently available.')
            else
              ..._tenants.map(_tenantChoice),
          ],
          const SizedBox(height: MobileSpacing.lg),
          FilledButton(
            onPressed:
                _saving ||
                    (_isRegistering &&
                        (_tenants.isEmpty || _selectedTenantIds.isEmpty))
                ? null
                : _authenticate,
            child: Text(
              _saving
                  ? 'Please wait…'
                  : _isRegistering
                  ? 'Submit application'
                  : 'Sign in',
            ),
          ),
        ],
      ),
    ),
  );

  Widget _tenantChoice(Map<String, dynamic> tenant) {
    final id = _string(tenant['id']);
    final name = _string(tenant['name']).isEmpty
        ? 'Hospitality business'
        : _string(tenant['name']);
    final venues = tenant['venues'] is List
        ? (tenant['venues'] as List)
              .map(_string)
              .where((value) => value.isNotEmpty)
        : const <String>[];
    final isSelected = _selectedTenantIds.contains(id);
    return CheckboxListTile(
      key: ValueKey('rider-tenant-$id'),
      value: isSelected,
      contentPadding: EdgeInsets.zero,
      title: Text(name),
      subtitle: Text(
        venues.isEmpty ? 'No active venues listed' : venues.join(', '),
      ),
      onChanged: id.isEmpty || (_selectedTenantIds.length >= 20 && !isSelected)
          ? null
          : (selected) => setState(() {
              if (selected == true) {
                _selectedTenantIds.add(id);
              } else {
                _selectedTenantIds.remove(id);
              }
            }),
    );
  }

  Widget _buildDashboard() {
    final dashboard = _dashboard!;
    final links = _maps(dashboard['tenantLinks']);
    final deliveries = _maps(dashboard['deliveries']);
    final notifications = _maps(dashboard['notifications']);
    final hasApprovedTenant = links.any(
      (link) => _string(link['status']).toLowerCase() == 'approved',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasApprovedTenant)
          Padding(
            padding: const EdgeInsets.only(bottom: MobileSpacing.sm),
            child: Row(
              children: [
                _Metric(label: 'Trips', value: dashboard['trips']),
                const SizedBox(width: MobileSpacing.xs),
                _Metric(label: 'Loading', value: dashboard['ordersLoading']),
                const SizedBox(width: MobileSpacing.xs),
                _Metric(
                  label: 'Fulfilled',
                  value: dashboard['ordersFulfilled'],
                ),
                const SizedBox(width: MobileSpacing.xs),
                _Metric(label: 'Pending', value: dashboard['ordersPending']),
              ],
            ),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(MobileSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Tenant applications',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: MobileSpacing.xs),
                if (links.isEmpty)
                  const Text('No tenant applications yet.')
                else
                  ...links.map(_tenantLink),
              ],
            ),
          ),
        ),
        const SizedBox(height: MobileSpacing.sm),
        if (hasApprovedTenant)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(MobileSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Deliveries',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh deliveries',
                        onPressed: _loadDashboard,
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  const Text(
                    'Available deliveries can be claimed. Update status and share coordinates while a delivery is in transit.',
                  ),
                  const SizedBox(height: MobileSpacing.sm),
                  if (deliveries.isEmpty)
                    const Text('No deliveries available right now.')
                  else
                    ...deliveries.map(_deliveryCard),
                ],
              ),
            ),
          )
        else
          const Card(
            child: Padding(
              padding: EdgeInsets.all(MobileSpacing.md),
              child: Text(
                'Your delivery dashboard and available orders appear after a tenant approves your application.',
              ),
            ),
          ),
        const SizedBox(height: MobileSpacing.sm),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(MobileSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Notifications',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: MobileSpacing.xs),
                if (notifications.isEmpty)
                  const Text('No notifications yet.')
                else
                  ...notifications.map(_notification),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _tenantLink(Map<String, dynamic> link) {
    final status = _string(link['status']);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(_string(link['tenantName'])),
      subtitle: Text('Requested ${_date(link['requestedAt'])}'),
      trailing: Chip(label: Text(status)),
    );
  }

  Widget _deliveryCard(Map<String, dynamic> delivery) {
    final id = _string(delivery['id']);
    final status = _string(delivery['status']);
    final lowerStatus = status.toLowerCase();
    final isBusy = _busyId == id;
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      margin: const EdgeInsets.only(top: MobileSpacing.xs),
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Order #${_string(delivery['orderNumber'])}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(_string(delivery['tenantName'])),
            if (_string(delivery['deliveryAddress']).isNotEmpty)
              Text(_string(delivery['deliveryAddress'])),
            const SizedBox(height: MobileSpacing.xxs),
            Text('Status: $status'),
            const SizedBox(height: MobileSpacing.xs),
            if (lowerStatus == 'pending')
              FilledButton.tonal(
                onPressed: isBusy ? null : () => _claim(delivery),
                child: Text(isBusy ? 'Claiming…' : 'Claim delivery'),
              ),
            if (lowerStatus == 'assigned')
              FilledButton(
                onPressed: isBusy
                    ? null
                    : () => _updateStatus(delivery, 'InTransit'),
                child: const Text('Picked up / In transit'),
              ),
            if (lowerStatus == 'intransit') ...[
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      initialValue: _locationCoordinates['$id:latitude'],
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      onChanged: (value) =>
                          _locationCoordinates['$id:latitude'] = value,
                      decoration: const InputDecoration(
                        labelText: 'Latitude',
                        hintText: 'e.g. 5.6037',
                      ),
                    ),
                  ),
                  const SizedBox(width: MobileSpacing.xs),
                  Expanded(
                    child: TextFormField(
                      initialValue: _locationCoordinates['$id:longitude'],
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      onChanged: (value) =>
                          _locationCoordinates['$id:longitude'] = value,
                      decoration: const InputDecoration(
                        labelText: 'Longitude',
                        hintText: 'e.g. -0.1870',
                      ),
                    ),
                  ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: isBusy
                    ? null
                    : () => _updateLocation(
                        delivery,
                        _locationCoordinates['$id:latitude'] ?? '',
                        _locationCoordinates['$id:longitude'] ?? '',
                      ),
                icon: const Icon(Icons.location_on_outlined),
                label: Text(isBusy ? 'Updating…' : 'Update location'),
              ),
              FilledButton(
                onPressed: isBusy
                    ? null
                    : () => _updateStatus(delivery, 'Delivered'),
                child: const Text('Mark delivered'),
              ),
              OutlinedButton(
                onPressed: isBusy
                    ? null
                    : () => _updateStatus(delivery, 'Failed'),
                child: const Text('Report failed'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _notification(Map<String, dynamic> notification) {
    final id = _string(notification['id']);
    final isRead = notification['isRead'] == true;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(isRead ? Icons.notifications_none : Icons.notifications),
      title: Text(_string(notification['title'])),
      subtitle: Text(
        '${_string(notification['body'])}\n${_date(notification['createdAt'])}',
      ),
      isThreeLine: true,
      trailing: isRead
          ? const Icon(Icons.check, semanticLabel: 'Read')
          : TextButton(
              onPressed: _busyId == id ? null : () => _markNotificationRead(id),
              child: const Text('Mark read'),
            ),
    );
  }
}

class _MessageBanner extends StatelessWidget {
  const _MessageBanner({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: MobileSpacing.sm),
    padding: const EdgeInsets.all(MobileSpacing.sm),
    decoration: BoxDecoration(
      color: isError
          ? Theme.of(context).colorScheme.errorContainer
          : Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(MobileRadius.control),
    ),
    child: Text(message),
  );
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final dynamic value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: MobileSpacing.buttonVertical,
          horizontal: MobileSpacing.xxsPlus,
        ),
        child: Column(
          children: [
            Text(
              value is num ? value.toString() : '0',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
      ),
    ),
  );
}

List<Map<String, dynamic>> _maps(dynamic value) => value is List
    ? value
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList()
    : const [];

String _string(dynamic value) => value?.toString() ?? '';

String? _required(String? value) =>
    value == null || value.trim().isEmpty ? 'This field is required.' : null;

String _date(dynamic value) {
  final parsed = DateTime.tryParse(_string(value));
  if (parsed == null) return '';
  final local = parsed.toLocal();
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
}

String _message(Object error) =>
    error is ApiFailure ? error.message : error.toString();
