import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _invoices = [];
  List<Map<String, dynamic>> _entitlements = [];
  List<Map<String, dynamic>> _usage = [];
  List<Map<String, dynamic>> _availableAddons = [];
  List<Map<String, dynamic>> _activeAddons = [];
  Map<String, dynamic>? _subscription;
  Map<String, dynamic>? _paymentOptions;
  Map<String, dynamic>? _entitlementSummary;
  bool _loading = true;
  bool _saving = false;
  bool _allowed = true;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _load();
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
      if (role != 'Owner' && role != 'Manager') {
        if (!mounted) return;
        setState(() {
          _allowed = false;
          _loading = false;
        });
        return;
      }

      final results = await Future.wait<dynamic>([
        hospitalityApi.getRows(
          'subscription/plans',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getJson(
          'subscription',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'subscription/invoices',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getJson(
          'subscription/entitlements',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getJson(
          'subscription/addons',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'subscription/usage',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getJson(
          'subscription/payment-partners',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _allowed = true;
        _plans = results[0] as List<Map<String, dynamic>>;
        _subscription = results[1] is Map
            ? Map<String, dynamic>.from(results[1] as Map)
            : null;
        _invoices = results[2] as List<Map<String, dynamic>>;
        if (results[3] is Map) {
          final summary = Map<String, dynamic>.from(results[3] as Map);
          _entitlementSummary = summary;
          final entitlements = summary['entitlements'];
          _entitlements = entitlements is List
              ? entitlements
                    .whereType<Map>()
                    .map((item) => Map<String, dynamic>.from(item))
                    .toList()
              : [];
        }
        if (results[4] is Map) {
          final addons = Map<String, dynamic>.from(results[4] as Map);
          _availableAddons = (addons['availableAddons'] is List)
              ? (addons['availableAddons'] as List)
                    .whereType<Map>()
                    .map((item) => Map<String, dynamic>.from(item))
                    .toList()
              : [];
          _activeAddons = (addons['activeAddons'] is List)
              ? (addons['activeAddons'] as List)
                    .whereType<Map>()
                    .map((item) => Map<String, dynamic>.from(item))
                    .toList()
              : [];
        }
        _usage = results[5] as List<Map<String, dynamic>>;
        _paymentOptions = results[6] is Map
            ? Map<String, dynamic>.from(results[6] as Map)
            : null;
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

  Future<bool> _confirm(String title, String detail, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _runAction(
    String successMessage,
    Future<dynamic> Function() action,
  ) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final response = await action();
      if (!mounted) return;
      setState(() => _notice = successMessage);
      if (response is Map && response['paymentUrl'] is String) {
        final uri = Uri.tryParse(response['paymentUrl'] as String);
        if (uri != null) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      }
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setCancellation(bool cancel) async {
    if (!await _confirm(
      cancel
          ? 'Cancel subscription at period end?'
          : 'Undo scheduled cancellation?',
      cancel
          ? 'The active package remains available until the current period ends.'
          : 'Your subscription will continue renewing under the current package.',
      cancel ? 'Schedule cancellation' : 'Keep subscription',
    )) {
      return;
    }
    await _runAction(
      cancel
          ? 'Subscription is scheduled to end at the period end.'
          : 'Scheduled cancellation removed.',
      () => hospitalityApi.putJson(
        'subscription/cancellation',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'cancelAtPeriodEnd': cancel},
      ),
    );
  }

  Future<void> _setAutoRenew(bool enabled) async {
    await _runAction(
      enabled ? 'Automatic renewal enabled.' : 'Automatic renewal disabled.',
      () => hospitalityApi.putJson(
        'subscription/auto-renew',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'autoRenew': enabled},
      ),
    );
  }

  Future<void> _addAddon(Map<String, dynamic> addon) async {
    final moduleKey = _string(addon, 'moduleKey');
    final name = _string(addon, 'displayName') ?? 'add-on';
    if (moduleKey == null) return;
    if (!await _confirm(
      'Add $name?',
      'This add-on is scheduled for the next billing period.',
      'Add add-on',
    )) {
      return;
    }
    await _runAction(
      'Add-on scheduled for the next billing period.',
      () => hospitalityApi.postJson(
        'subscription/addons/$moduleKey',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
    );
  }

  Future<void> _subscribeFreeOrTrial(Map<String, dynamic> plan) async {
    final planType = _string(plan, 'planType');
    final trialDays = _integer(plan, 'trialDays');
    final planId = _string(plan, 'id');
    if (planId == null) return;
    final startTrial = planType == 'paid' && (trialDays ?? 0) > 0;
    final title = startTrial
        ? 'Start ${_string(plan, 'displayName') ?? 'trial'}?'
        : 'Activate ${_string(plan, 'displayName') ?? 'plan'}?';
    if (!await _confirm(
      title,
      startTrial
          ? 'A $trialDays-day trial will start without an immediate payment.'
          : 'The free plan will remain active until you change or cancel it.',
      startTrial ? 'Start trial' : 'Activate plan',
    )) {
      return;
    }
    await _runAction(
      startTrial ? 'Trial started.' : 'Free plan activated.',
      () => hospitalityApi.postJson(
        'subscription',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'tenantId': widget.session.tenant,
          'planId': planId,
          'billingCycle': 'monthly',
          'paymentMethod': '',
          'paymentPhone': null,
          'paymentNetwork': null,
          'paymentEmail': null,
          'autoRenew': false,
          'startTrial': startTrial,
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Subscription & billing'),
      actions: [
        IconButton(
          tooltip: 'Refresh subscription',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : !_allowed
        ? const _SubscriptionEmpty(
            title: 'Access restricted',
            detail: 'Owner or Manager access is required.',
          )
        : _error != null
        ? _SubscriptionError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              children: [
                if (_notice != null)
                  _SubscriptionBanner(message: _notice!, error: false),
                _subscriptionCard(),
                const SizedBox(height: MobileSpacing.fieldInset),
                _entitlementCard(),
                const SizedBox(height: MobileSpacing.fieldInset),
                _plansCard(),
                const SizedBox(height: MobileSpacing.fieldInset),
                _addonsCard(),
                const SizedBox(height: MobileSpacing.fieldInset),
                _usageCard(),
                const SizedBox(height: MobileSpacing.fieldInset),
                _invoiceCard(),
              ],
            ),
          ),
  );

  Widget _subscriptionCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Current subscription',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.xs),
          if (_subscription == null)
            const Text(
              'No active subscription record.',
              style: TextStyle(color: MobilePalette.mutedText),
            )
          else ...[
            _SubscriptionLine(
              label: 'Plan',
              value:
                  _string(_subscription!, 'displayName') ??
                  _string(_subscription!, 'planName') ??
                  'Unavailable',
            ),
            _SubscriptionLine(
              label: 'Status',
              value: _string(_subscription!, 'status') ?? 'Unknown',
            ),
            _SubscriptionLine(
              label: 'Cycle',
              value: _string(_subscription!, 'billingCycle') ?? 'Unavailable',
            ),
            _SubscriptionLine(
              label: 'Period ends',
              value:
                  _string(_subscription!, 'currentPeriodEnd') ?? 'Unavailable',
            ),
            _SubscriptionLine(
              label: 'Auto-renew',
              value: _subscription!['autoRenew'] == true
                  ? 'Enabled'
                  : 'Disabled',
            ),
            if (_subscription!['status'] != null) ...[
              const SizedBox(height: MobileSpacing.xs),
              if (_subscription!['status'] == 'active' ||
                  _subscription!['status'] == 'trialing')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _setCancellation(
                          _subscription!['cancelAtPeriodEnd'] != true,
                        ),
                  child: Text(
                    _subscription!['cancelAtPeriodEnd'] == true
                        ? 'Undo cancellation'
                        : 'Cancel at period end',
                  ),
                ),
              const SizedBox(height: MobileSpacing.xs),
              if (_subscription!['planType'] != 'free')
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Automatic renewal'),
                  value: _subscription!['autoRenew'] == true,
                  onChanged: _saving
                      ? null
                      : (enabled) => _setAutoRenew(enabled),
                ),
            ],
          ],
        ],
      ),
    ),
  );

  Widget _entitlementCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Entitlements',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.xs),
          if (_entitlementSummary != null)
            _SubscriptionLine(
              label: 'Plan',
              value: _string(_entitlementSummary!, 'planKey') ?? 'Free/legacy',
            ),
          if (_paymentOptions != null)
            _SubscriptionLine(
              label: 'Payment provider',
              value: _string(_paymentOptions!, 'provider') ?? 'Not configured',
            ),
          if (_entitlements.isEmpty)
            const Text(
              'No entitlements are currently listed.',
              style: TextStyle(color: MobilePalette.mutedText),
            )
          else
            for (final entitlement in _entitlements)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: MobileSpacing.tight,
                ),
                child: Text(
                  '• ${_string(entitlement, 'displayName') ?? _string(entitlement, 'moduleKey') ?? 'Module'}',
                ),
              ),
        ],
      ),
    ),
  );

  Widget _plansCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Available plans',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.xs),
          if (_plans.isEmpty)
            const Text(
              'No plans are currently available.',
              style: TextStyle(color: MobilePalette.mutedText),
            )
          else
            for (final plan in _plans) ...[
              Card(
                color: MobilePalette.neutralSurfaceSubtle,
                child: ListTile(
                  title: Text(
                    _string(plan, 'displayName') ??
                        _string(plan, 'name') ??
                        'Plan',
                  ),
                  subtitle: Text(
                    '${_string(plan, 'planType') ?? 'Plan'} · '
                    '${_string(plan, 'currency') ?? 'Currency unavailable'}',
                  ),
                  trailing: plan['planType'] == 'free'
                      ? FilledButton(
                          onPressed: _saving
                              ? null
                              : () => _subscribeFreeOrTrial(plan),
                          child: const Text('Activate'),
                        )
                      : (_integer(plan, 'trialDays') ?? 0) > 0
                      ? FilledButton(
                          onPressed: _saving
                              ? null
                              : () => _subscribeFreeOrTrial(plan),
                          child: const Text('Trial'),
                        )
                      : null,
                ),
              ),
              const SizedBox(height: MobileSpacing.xs),
            ],
        ],
      ),
    ),
  );

  Widget _addonsCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Add-on services',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.xs),
          if (_availableAddons.isEmpty)
            const Text(
              'No self-service add-ons are available.',
              style: TextStyle(color: MobilePalette.mutedText),
            )
          else
            for (final addon in _availableAddons)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _string(addon, 'displayName') ??
                      _string(addon, 'moduleName') ??
                      'Add-on',
                ),
                trailing: FilledButton(
                  onPressed: _saving ? null : () => _addAddon(addon),
                  child: const Text('Add'),
                ),
              ),
          if (_activeAddons.isNotEmpty) ...[
            const SizedBox(height: MobileSpacing.xs),
            const Text(
              'Active or scheduled',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            for (final addon in _activeAddons)
              Text(
                '• ${_string(addon, 'moduleName') ?? _string(addon, 'displayName') ?? 'Add-on'}',
              ),
          ],
        ],
      ),
    ),
  );

  Widget _usageCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Usage',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.xs),
          if (_usage.isEmpty)
            const Text(
              'No usage meters are available for this period.',
              style: TextStyle(color: MobilePalette.mutedText),
            )
          else
            for (final meter in _usage)
              _SubscriptionLine(
                label:
                    _string(meter, 'displayName') ??
                    _string(meter, 'meterKey') ??
                    'Usage',
                value:
                    '${meter['quantity'] ?? 0} ${_string(meter, 'unit') ?? ''}',
              ),
        ],
      ),
    ),
  );

  Widget _invoiceCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Invoices',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.xs),
          if (_invoices.isEmpty)
            const Text(
              'No subscription invoices yet.',
              style: TextStyle(color: MobilePalette.mutedText),
            )
          else
            for (final invoice in _invoices)
              Card(
                color: MobilePalette.neutralSurfaceSubtle,
                child: ListTile(
                  title: Text(
                    '${_string(invoice, 'invoiceNumber') ?? 'Invoice'} · ${_string(invoice, 'status') ?? 'Unknown'}',
                  ),
                  subtitle: Text(
                    '${invoice['amount'] ?? 0} ${_string(invoice, 'currency') ?? ''}',
                  ),
                ),
              ),
        ],
      ),
    ),
  );
}

class _SubscriptionLine extends StatelessWidget {
  const _SubscriptionLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MobileSummaryRow(
    label: label,
    value: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
  );
}

class _SubscriptionBanner extends StatelessWidget {
  const _SubscriptionBanner({required this.message, required this.error});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: MobileSpacing.buttonVertical),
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

class _SubscriptionEmpty extends StatelessWidget {
  const _SubscriptionEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.receipt_long_outlined,
            size: MobileIconSize.emptyState,
            color: enamel,
          ),
          const SizedBox(height: MobileSpacing.buttonVertical),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: MobileSpacing.xxs),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: const TextStyle(color: MobilePalette.mutedText),
          ),
        ],
      ),
    ),
  );
}

class _SubscriptionError extends StatelessWidget {
  const _SubscriptionError({required this.message, required this.onRetry});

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
  return value?.toString();
}

int? _integer(Map<String, dynamic> record, String key) {
  final value = record[key];
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value');
}
