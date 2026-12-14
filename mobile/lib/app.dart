import 'dart:convert';
import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_context.dart';
import 'data/hospitality_api.dart';
import 'screens/staff_management_screen.dart';
import 'screens/shift_swaps_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/time_clock_screen.dart';
import 'screens/catalog_imports_screen.dart';
import 'screens/tenant_password_recovery_screen.dart';
import 'screens/incentive_eligibility_screen.dart';
import 'screens/dining_sections_screen.dart';
import 'screens/multi_venue_catalog_screen.dart';
import 'screens/meal_contract_operations_screen.dart';
import 'screens/delivery_rider_screen.dart';
import 'screens/meal_portal_screen.dart';
import 'screens/storefront_admin_screen.dart';
import 'screens/meal_booking_screen.dart';
import 'screens/admin_settings_screens.dart';
import 'screens/time_off_screen.dart';
import 'screens/supplier_directory_screen.dart';
import 'screens/purchase_orders_screen.dart';
import 'screens/procurement_requisitions_screen.dart';
import 'screens/procurement_policies_screen.dart';
import 'screens/operational_shifts_screen.dart';
import 'screens/shift_assignments_screen.dart';
import 'screens/payroll_screen.dart';
import 'screens/finance_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/audit_logs_screen.dart';
import 'screens/security_screen.dart';
import 'screens/subscription_screen.dart';
import 'screens/automations_screen.dart';
import 'screens/hotel_pms_screen.dart';
import 'screens/tourism_screen.dart';
import 'screens/tourism_partner_screen.dart';
import 'screens/orders_screen.dart';
import 'screens/kitchen_screen.dart';
import 'screens/dining_reservations_screen.dart';
import 'screens/waitlist_screen.dart';
import 'screens/deliveries_screen.dart';
import 'screens/menu_catalog_screen.dart';
import 'screens/inventory_counts_screen.dart';
import 'screens/inventory_cost_control_screen.dart';
import 'screens/payments_screen.dart';
import 'screens/crm_screen.dart';
import 'screens/fleet_screen.dart';
import 'data/tenant_workflows.dart';
import 'ui/mobile_navigation_scaffold.dart';
import 'ui/mobile_theme.dart';

class HospitalityMobileApp extends StatefulWidget {
  const HospitalityMobileApp({super.key});

  @override
  State<HospitalityMobileApp> createState() => _HospitalityMobileAppState();
}

class _HospitalityMobileAppState extends State<HospitalityMobileApp> {
  final _appLinks = AppLinks();
  final _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<Uri>? _linkSubscription;

  @override
  void initState() {
    super.initState();
    _handleInitialLink();
    _linkSubscription = _appLinks.uriLinkStream.listen(
      _handleAppLink,
      onError: (Object error) =>
          _showAppMessage('Could not process the sign-in link: $error'),
    );
  }

  @override
  void dispose() {
    _linkSubscription?.cancel();
    super.dispose();
  }

  Future<void> _handleInitialLink() async {
    try {
      final uri = await _appLinks.getInitialLink();
      if (uri != null) _handleAppLink(uri);
    } catch (error) {
      _showAppMessage('Could not read the app link: $error');
    }
  }

  void _handleAppLink(Uri uri) {
    if (uri.scheme == 'hospitalityos' &&
        uri.host == 'auth' &&
        uri.path == '/link-callback/google') {
      unawaited(_completeGoogleLink(uri));
      return;
    }
    _openLinkedStorefront(uri);
  }

  Future<void> _completeGoogleLink(Uri uri) async {
    final providerError = uri.queryParameters['error'];
    if (providerError != null) {
      _showAppMessage('Google account connection failed: $providerError');
      return;
    }
    final code = uri.queryParameters['code'];
    final state = uri.queryParameters['state'];
    if (code == null || state == null) {
      _showAppMessage('Google did not return a valid account-link response.');
      return;
    }
    try {
      final tenant = await hospitalityApi.savedTenant(ApiPrincipal.tenant);
      if (tenant == null || tenant.isEmpty) {
        throw const ApiFailure(
          'Sign in to your tenant again before completing Google account linking.',
        );
      }
      await hospitalityApi.postJson(
        'auth/oauth/google/link/callback',
        principal: ApiPrincipal.tenant,
        tenant: tenant,
        body: {'code': code, 'state': state},
      );
      _showAppMessage('Google account connected. Refresh Security to see it.');
    } catch (error) {
      _showAppMessage('Could not connect Google account: $error');
    }
  }

  void _showAppMessage(String message) {
    final appContext = _navigatorKey.currentContext;
    if (appContext == null) return;
    ScaffoldMessenger.maybeOf(
      appContext,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }

  void _openLinkedStorefront(Uri uri) {
    final tenant =
        uri.queryParameters['tenant'] ??
        uri.queryParameters['subdomain'] ??
        (uri.host.contains('.') ? null : uri.host);
    if (tenant == null || tenant.trim().isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => CustomerShell(initialTenant: tenant.trim()),
        ),
        (_) => false,
      );
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
    valueListenable: mobileThemeMode,
    builder: (context, themeMode, _) => MaterialApp(
      title: 'HospitalityOS',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      themeMode: themeMode,
      theme: buildMobileTheme(),
      darkTheme: buildMobileDarkTheme(),
      builder: (context, child) => _ConnectivityBanner(child: child),
      home: const WelcomeScreen(),
    ),
  );
}

class _ConnectivityBanner extends StatefulWidget {
  const _ConnectivityBanner({required this.child});

  final Widget? child;

  @override
  State<_ConnectivityBanner> createState() => _ConnectivityBannerState();
}

class _ConnectivityBannerState extends State<_ConnectivityBanner> {
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _subscription = Connectivity().onConnectivityChanged.listen((results) {
      final offline =
          results.isEmpty ||
          results.every((result) => result == ConnectivityResult.none);
      if (mounted) setState(() => _offline = offline);
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (_offline)
        const Material(
          color: amber,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: MobileSpacing.md,
                vertical: MobileSpacing.xs,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.wifi_off,
                    size: MobileIconSize.tiny,
                    color: enamel,
                  ),
                  SizedBox(width: MobileSpacing.xs),
                  Text(
                    'You are offline',
                    style: TextStyle(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      Expanded(child: widget.child ?? const SizedBox.shrink()),
    ],
  );
}

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: MobileLayout.dialogMaxWidth,
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              MobileSpacing.xl,
              MobileSpacing.xxxlPlus,
              MobileSpacing.xl,
              MobileSpacing.xlPlus,
            ),
            children: [
              const _BrandMark(),
              const SizedBox(height: MobileSpacing.heroGap),
              Text(
                'Hospitality,\nin good order.',
                style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w800,
                  height: MobileTypography.tightLineHeight,
                  letterSpacing: MobileTypography.displayLetterSpacing,
                ),
              ),
              const SizedBox(height: MobileSpacing.fieldInset),
              Text(
                'Choose how you want to use HospitalityOS.',
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: MobilePalette.alternateNeutralText,
                  height: MobileTypography.relaxedLineHeight,
                ),
              ),
              const SizedBox(height: MobileSpacing.xxl),
              _WelcomeAction(
                icon: Icons.storefront_outlined,
                title: 'Run your venue',
                detail: 'Orders, people, rooms, inventory and more',
                primary: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const TenantSignInScreen()),
                ),
              ),
              const SizedBox(height: MobileSpacing.sm),
              _WelcomeAction(
                icon: Icons.restaurant_menu,
                title: 'Order from a venue',
                detail: 'Browse a menu, place an order or book a table',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CustomerShell()),
                ),
              ),
              const SizedBox(height: MobileSpacing.sm),
              _WelcomeAction(
                icon: Icons.delivery_dining_outlined,
                title: 'Deliver orders',
                detail: 'Sign in or register as a delivery rider',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const DeliveryRiderScreen(),
                  ),
                ),
              ),
              const SizedBox(height: MobileSpacing.sm),
              _WelcomeAction(
                icon: Icons.lunch_dining_outlined,
                title: 'Meal plan member',
                detail: 'Place meals and manage your contract preferences',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const MealPortalMemberScreen(),
                  ),
                ),
              ),
              const SizedBox(height: MobileSpacing.sm),
              _WelcomeAction(
                icon: Icons.domain_outlined,
                title: 'Meal plan administrator',
                detail: 'Manage members, orders and your meal contract',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const MealPortalAdminScreen(),
                  ),
                ),
              ),
              const SizedBox(height: MobileSpacing.xlPlus),
              const _ApiEnvironmentNote(),
            ],
          ),
        ),
      ),
    ),
  );
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: MobileLayout.compactIconContainerSize,
        height: MobileLayout.compactIconContainerSize,
        decoration: BoxDecoration(
          color: enamel,
          borderRadius: BorderRadius.circular(MobileRadius.compactPlus),
        ),
        child: const Icon(
          Icons.room_service_outlined,
          color: Colors.white,
          size: MobileIconSize.medium,
        ),
      ),
      const SizedBox(width: MobileSpacing.inline),
      const Text(
        'HOSPITALITYOS',
        style: TextStyle(
          color: enamel,
          fontSize: MobileTypography.body,
          fontWeight: FontWeight.w800,
          letterSpacing: MobileTypography.brandLetterSpacing,
        ),
      ),
    ],
  );
}

class _WelcomeAction extends StatelessWidget {
  const _WelcomeAction({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => Material(
    color: primary ? enamel : Colors.white,
    borderRadius: BorderRadius.circular(MobileRadius.control),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(MobileRadius.control),
      child: Container(
        padding: const EdgeInsets.all(MobileSpacing.mdPlus),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(MobileRadius.control),
          border: Border.all(color: primary ? enamel : line),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: primary ? Colors.white : indigo,
              size: MobileIconSize.standard,
            ),
            const SizedBox(width: MobileSpacing.mdCompact),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: primary ? Colors.white : ink,
                      fontWeight: FontWeight.w700,
                      fontSize: MobileTypography.title,
                    ),
                  ),
                  const SizedBox(height: MobileSpacing.tight),
                  Text(
                    detail,
                    style: TextStyle(
                      color: primary
                          ? MobilePalette.onDarkText
                          : MobilePalette.mutedText,
                      fontSize: MobileTypography.bodySmall,
                      height: MobileTypography.bodyLineHeight,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right,
              color: primary ? Colors.white : MobilePalette.mutedText,
            ),
          ],
        ),
      ),
    ),
  );
}

class _ApiEnvironmentNote extends StatefulWidget {
  const _ApiEnvironmentNote();

  @override
  State<_ApiEnvironmentNote> createState() => _ApiEnvironmentNoteState();
}

class _ApiEnvironmentNoteState extends State<_ApiEnvironmentNote> {
  bool _checking = false;
  bool? _connected;
  String? _error;

  Future<void> _checkConnection() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      await hospitalityApi.checkHealth();
      if (!mounted) return;
      setState(() => _connected = true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _connected = false;
        _error = error.toString();
      });
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'API endpoint: ${HospitalityApi.defaultBaseUrl}',
        style: const TextStyle(
          color: MobilePalette.mutedText,
          fontSize: MobileTypography.bodySmall,
          height: MobileTypography.relaxedLineHeight,
        ),
      ),
      Row(
        children: [
          Icon(
            _checking
                ? Icons.sync
                : _connected == true
                ? Icons.check_circle_outline
                : _connected == false
                ? Icons.error_outline
                : Icons.cloud_outlined,
            size: MobileIconSize.small,
            color: _checking
                ? MobilePalette.mutedText
                : _connected == true
                ? MobilePalette.successText
                : _connected == false
                ? MobilePalette.errorText
                : MobilePalette.mutedText,
          ),
          const SizedBox(width: MobileSpacing.xs),
          Expanded(
            child: Text(
              _checking
                  ? 'Checking backend…'
                  : _connected == true
                  ? 'Backend connected'
                  : _connected == false
                  ? 'Backend unavailable'
                  : 'Connection not checked',
              style: const TextStyle(color: MobilePalette.mutedText),
            ),
          ),
          TextButton(
            onPressed: _checking ? null : _checkConnection,
            child: Text(_connected == false ? 'Retry' : 'Check connection'),
          ),
        ],
      ),
      if (_error != null)
        Text(
          _error!,
          style: const TextStyle(
            color: MobilePalette.errorText,
            fontSize: MobileTypography.bodySmall,
          ),
        ),
    ],
  );
}

class TenantSignInScreen extends StatefulWidget {
  const TenantSignInScreen({super.key});

  @override
  State<TenantSignInScreen> createState() => _TenantSignInScreenState();
}

class _TenantSignInScreenState extends State<TenantSignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _tenant = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _tenant.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final tenant = _tenant.text.trim();
    try {
      var response = await hospitalityApi.postJson(
        'auth/login',
        principal: ApiPrincipal.tenant,
        tenant: tenant,
        authenticated: false,
        body: {
          'email': _email.text.trim(),
          'password': _password.text,
          'subdomain': tenant,
        },
      );
      if (response is Map && response['mfaRequired'] == true) {
        if (!mounted) return;
        final code = await _askForMfaCode(context);
        if (code == null || !mounted) return;
        response = await hospitalityApi.postJson(
          'auth/mfa/verify-login',
          principal: ApiPrincipal.tenant,
          tenant: tenant,
          authenticated: false,
          body: {
            'challengeToken': response['mfaChallengeToken'],
            'code': code,
            'subdomain': tenant,
          },
        );
      }
      if (response is! Map<String, dynamic>) {
        throw const ApiFailure(
          'The sign-in endpoint returned an invalid response.',
        );
      }
      await hospitalityApi.saveTokens(ApiPrincipal.tenant, tenant, response);
      await hospitalityApi.saveTenant(ApiPrincipal.tenant, tenant);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => TenantShell(
            session: MobileSession(
              principal: ApiPrincipal.tenant,
              tenant: tenant,
              email: _email.text.trim(),
            ),
          ),
        ),
        (_) => false,
      );
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not connect to the API: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Tenant sign in')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: MobileLayout.dialogMaxWidth,
        ),
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(MobileSpacing.lgPlus),
            children: [
              Text(
                'Welcome back',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: MobileSpacing.xs),
              const Text(
                'Use your organization’s tenant subdomain and staff account.',
                style: TextStyle(
                  color: MobilePalette.mutedText,
                  height: MobileTypography.relaxedLineHeight,
                ),
              ),
              const SizedBox(height: MobileSpacing.xl),
              _LabeledField(
                label: 'Tenant subdomain',
                controller: _tenant,
                hint: 'your-venue',
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter your tenant subdomain.'
                    : null,
                textInputAction: TextInputAction.next,
                prefixIcon: Icons.domain_outlined,
              ),
              const SizedBox(height: MobileSpacing.mdCompact),
              _LabeledField(
                label: 'Email',
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                prefixIcon: Icons.mail_outline,
                validator: (value) =>
                    value == null ||
                        !value.contains('@') ||
                        !value.contains('.')
                    ? 'Enter a valid email address.'
                    : null,
              ),
              const SizedBox(height: MobileSpacing.mdCompact),
              _LabeledField(
                label: 'Password',
                controller: _password,
                obscureText: _obscure,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _signIn(),
                prefixIcon: Icons.lock_outline,
                suffix: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
                validator: (value) => value == null || value.isEmpty
                    ? 'Enter your password.'
                    : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: MobileSpacing.fieldInset),
                _InlineError(_error!),
              ],
              const SizedBox(height: MobileSpacing.lg),
              FilledButton(
                onPressed: _busy ? null : _signIn,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: MobileSpacing.sm,
                  ),
                  child: _busy
                      ? const SizedBox(
                          height: MobileSpacing.lg,
                          width: MobileSpacing.lg,
                          child: CircularProgressIndicator(
                            strokeWidth: MobileLayout.progressStrokeWidth,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Sign in'),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy
                      ? null
                      : () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => TenantPasswordRecoveryScreen(
                              tenant: _tenant.text.trim(),
                              initialEmail: _email.text.trim(),
                            ),
                          ),
                        ),
                  child: const Text('Forgot password?'),
                ),
              ),
              const SizedBox(height: MobileSpacing.md),
              const _ApiEnvironmentNote(),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<String?> _askForMfaCode(BuildContext context) async {
  final controller = TextEditingController();
  final code = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Two-step verification'),
      content: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        maxLength: 10,
        decoration: const InputDecoration(labelText: 'Authenticator code'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: const Text('Verify'),
        ),
      ],
    ),
  );
  controller.dispose();
  return code?.isEmpty == true ? null : code;
}

class TenantShell extends StatefulWidget {
  const TenantShell({super.key, required this.session});

  final MobileSession session;

  @override
  State<TenantShell> createState() => _TenantShellState();
}

class _TenantShellState extends State<TenantShell> {
  int _tab = 0;
  List<Map<String, dynamic>> _venues = [];
  String? _venueId;
  String? _venueError;

  @override
  void initState() {
    super.initState();
    _loadVenues();
  }

  Future<void> _loadVenues() async {
    try {
      final venues = await hospitalityApi.getRows(
        'venues',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (!mounted) return;
      setState(() {
        _venues = venues;
        if (_venueId == null && venues.length == 1) {
          _venueId = _stringValue(venues.first, ['id', 'venueId']);
        }
        _venueError = null;
      });
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _venueError = error.message);
    } catch (error) {
      if (mounted) {
        setState(() => _venueError = 'Could not load venues: $error');
      }
    }
  }

  String get _venueName {
    for (final venue in _venues) {
      if (_stringValue(venue, ['id', 'venueId']) == _venueId) {
        return _stringValue(venue, ['name', 'displayName']) ?? 'Select a venue';
      }
    }
    return widget.session.tenant;
  }

  Future<void> _signOut() async {
    await hospitalityApi.clearTokens(
      ApiPrincipal.tenant,
      widget.session.tenant,
    );
    await hospitalityApi.clearSavedTenant(ApiPrincipal.tenant);
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const WelcomeScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      TenantOverviewTab(
        session: widget.session,
        venueId: _venueId,
        venueName: _venueName,
        venueError: _venueError,
        onRefresh: _loadVenues,
        onOpenModule: _openModule,
      ),
      TenantModulesTab(
        session: widget.session,
        venueId: _venueId,
        title: 'Bookings',
        moduleTitles: const {
          'Reservations',
          'Tables',
          'Dining sections',
          'Waitlist',
          'Hotel PMS',
          'Tourism',
          'Tourism partners',
          'Shift assignments',
        },
        onOpenModule: _openModule,
      ),
      TenantModulesTab(
        session: widget.session,
        venueId: _venueId,
        title: 'Orders',
        moduleTitles: const {
          'Orders',
          'Kitchen',
          'Deliveries',
          'Menu',
          'Menu categories',
          'Storefront signups',
          'Storefront dashboard',
          'Storefront operations',
          'Meal booking',
          'Meal plans',
          'Meal schedules',
          'Meal types',
          'Contract invoices',
          'Multi-venue catalog',
        },
        onOpenModule: _openModule,
      ),
      TenantModulesTab(
        session: widget.session,
        venueId: _venueId,
        title: 'Finance',
        moduleTitles: const {
          'Finance',
          'Payments',
          'Transactions',
          'Payouts',
          'Settlements',
          'Payment accounts',
          'Payroll',
          'Reports',
          'Tax rates',
          'Subscription',
          'Cost control',
          'Incentive eligibility',
        },
        onOpenModule: _openModule,
      ),
      TenantMoreTab(
        session: widget.session,
        venues: _venues,
        venueId: _venueId,
        onSignOut: _signOut,
      ),
    ];
    return MobileNavigationScaffold(
      selectedIndex: _tab,
      onDestinationSelected: (index) => setState(() => _tab = index),
      body: IndexedStack(index: _tab, children: pages),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Home',
        ),
        NavigationDestination(
          icon: Icon(Icons.calendar_month_outlined),
          label: 'Bookings',
        ),
        NavigationDestination(
          icon: Icon(Icons.receipt_long_outlined),
          label: 'Orders',
        ),
        NavigationDestination(
          icon: Icon(Icons.account_balance_outlined),
          label: 'Finance',
        ),
        NavigationDestination(icon: Icon(Icons.more_horiz), label: 'More'),
      ],
      appBar: AppBar(
        toolbarHeight: MobileLayout.tenantToolbarHeight,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'HOSPITALITYOS',
              style: TextStyle(
                fontSize: MobileTypography.caption,
                letterSpacing: MobileTypography.navigationBrandLetterSpacing,
                color: MobilePalette.onDarkMutedText,
              ),
            ),
            const SizedBox(height: MobileSpacing.dense),
            if (_venues.isNotEmpty)
              DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _venueId,
                  hint: const Text(
                    'Select a venue',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: MobileTypography.title,
                    ),
                  ),
                  dropdownColor: enamel,
                  iconEnabledColor: Colors.white,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: MobileTypography.title,
                    fontWeight: FontWeight.w700,
                  ),
                  items: _venues
                      .map((venue) {
                        final id = _stringValue(venue, ['id', 'venueId']);
                        return DropdownMenuItem(
                          value: id,
                          child: Text(
                            _stringValue(venue, ['name', 'displayName']) ??
                                'Venue',
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      })
                      .where((item) => item.value != null)
                      .toList(),
                  onChanged: (value) => setState(() => _venueId = value),
                ),
              )
            else
              Text(
                _venueName,
                style: const TextStyle(
                  fontSize: MobileTypography.title,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh venue list',
            onPressed: _loadVenues,
            icon: const Icon(Icons.sync),
          ),
        ],
      ),
    );
  }

  void _openModule(ModuleSpec module) {
    if (module.requiresVenue && _venueId == null) {
      _showMessage(context, 'Select a venue before opening this module.');
      return;
    }
    if (module.title == 'Orders') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              OrdersScreen(session: widget.session, initialVenueId: _venueId),
        ),
      );
      return;
    }
    if (module.title == 'Kitchen') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              KitchenScreen(session: widget.session, initialVenueId: _venueId),
        ),
      );
      return;
    }
    if (module.title == 'Menu' || module.title == 'Menu categories') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MenuCatalogScreen(
            session: widget.session,
            initialVenueId: _venueId,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Dining sections') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              DiningSectionsScreen(session: widget.session, venueId: _venueId!),
        ),
      );
      return;
    }
    if (module.title == 'Incentive eligibility') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => IncentiveEligibilityScreen(
            session: widget.session,
            venueId: _venueId!,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Multi-venue catalog') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MultiVenueCatalogScreen(
            session: widget.session,
            venues: _venues,
            initialVenueId: _venueId,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Tables' || module.title == 'Reservations') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DiningReservationsScreen(
            session: widget.session,
            initialVenueId: _venueId,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Waitlist') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              WaitlistScreen(session: widget.session, initialVenueId: _venueId),
        ),
      );
      return;
    }
    if (module.title == 'Deliveries') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DeliveriesScreen(
            session: widget.session,
            initialVenueId: _venueId,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Shifts') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => OperationalShiftsScreen(
            session: widget.session,
            venueId: _venueId!,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Shift assignments') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ShiftAssignmentsScreen(
            session: widget.session,
            venueId: _venueId!,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Staff') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StaffManagementScreen(
            session: widget.session,
            venues: _venues,
            initialVenueId: _venueId,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Shift swaps') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              ShiftSwapsScreen(session: widget.session, venueId: _venueId!),
        ),
      );
      return;
    }
    if (module.title == 'Time clock') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              TimeClockScreen(session: widget.session, venueId: _venueId!),
        ),
      );
      return;
    }
    if (module.title == 'Time off') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              TimeOffScreen(session: widget.session, venueId: _venueId),
        ),
      );
      return;
    }
    if (module.title == 'Payroll') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PayrollScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Finance') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FinanceScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Payments' ||
        module.title == 'Transactions' ||
        module.title == 'Payouts' ||
        module.title == 'Settlements' ||
        module.title == 'Payment accounts') {
      final initialTab = switch (module.title) {
        'Transactions' => 2,
        'Payouts' => 3,
        'Settlements' => 4,
        _ => 0,
      };
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PaymentsScreen(
            session: widget.session,
            initialTab: initialTab,
            accountManagement: module.title == 'Payment accounts',
          ),
        ),
      );
      return;
    }
    if (module.title == 'Suppliers') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SupplierDirectoryScreen(
            session: widget.session,
            venueId: _venueId,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Purchase orders') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              PurchaseOrdersScreen(session: widget.session, venueId: _venueId),
        ),
      );
      return;
    }
    if (module.title == 'Requisitions') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ProcurementRequisitionsScreen(
            session: widget.session,
            venueId: _venueId,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Procurement policies') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ProcurementPoliciesScreen(
            session: widget.session,
            venueId: _venueId,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Catalog imports') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              CatalogImportsScreen(session: widget.session, venueId: _venueId),
        ),
      );
      return;
    }
    if (module.title == 'Inventory counts') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => InventoryCountsScreen(
            session: widget.session,
            initialVenueId: _venueId,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Cost control') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => InventoryCostControlScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Notifications') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => NotificationsScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Storefront signups') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              StorefrontRegistrationsScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Storefront dashboard') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StorefrontDashboardScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Storefront operations') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StorefrontOperationsScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Meal booking') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MealBookingScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Meal plans' ||
        module.title == 'Meal schedules' ||
        module.title == 'Meal types' ||
        module.title == 'Contract invoices') {
      final initialTab = switch (module.title) {
        'Meal schedules' => 'Schedules',
        'Meal types' => 'Meal types',
        'Contract invoices' => 'Billing',
        _ => 'Plans',
      };
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MealContractOperationsScreen(
            session: widget.session,
            initialTab: initialTab,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Storefront setup') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StorefrontSettingsScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'User access') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => UserAccessScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Settings') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SettingsScreen(
            onOpenTaxRates: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    TaxRatesScreen(session: widget.session, venueId: _venueId),
              ),
            ),
            onOpenIntegrations: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => IntegrationsScreen(session: widget.session),
              ),
            ),
            onOpenSubscription: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SubscriptionScreen(session: widget.session),
              ),
            ),
          ),
        ),
      );
      return;
    }
    if (module.title == 'Tax rates') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              TaxRatesScreen(session: widget.session, venueId: _venueId),
        ),
      );
      return;
    }
    if (module.title == 'Reports') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              ReportsScreen(session: widget.session, venueId: _venueId),
        ),
      );
      return;
    }
    if (module.title == 'Customers' ||
        module.title == 'Communications' ||
        module.title == 'Gift cards' ||
        module.title == 'Loyalty' ||
        module.title == 'Promotions') {
      final initialTab = switch (module.title) {
        'Communications' => 1,
        'Gift cards' => 2,
        'Loyalty' => 3,
        'Promotions' => 4,
        _ => 0,
      };
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CrmScreen(
            session: widget.session,
            venueId: _venueId,
            initialTab: initialTab,
          ),
        ),
      );
      return;
    }
    if (module.title == 'Fleet') {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => FleetScreen(session: widget.session)),
      );
      return;
    }
    if (module.title == 'Audit logs') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AuditLogsScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Security') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SecurityScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Subscription') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SubscriptionScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Automations') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AutomationsScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Hotel PMS') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              HotelPmsScreen(session: widget.session, initialVenueId: _venueId),
        ),
      );
      return;
    }
    if (module.title == 'Tourism') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TourismScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Tourism partners') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TourismPartnerScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'User profile') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => UserProfileScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Integrations') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => IntegrationsScreen(session: widget.session),
        ),
      );
      return;
    }
    if (module.title == 'Storefront channels') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => IntegrationsScreen(
            session: widget.session,
            initialTab: 'sales-channels',
          ),
        ),
      );
      return;
    }
    if (module.title == 'Notification templates') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => IntegrationsScreen(
            session: widget.session,
            initialTab: 'templates',
          ),
        ),
      );
      return;
    }
    if (module.title == 'API keys') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => IntegrationsScreen(
            session: widget.session,
            initialTab: 'api-keys',
            apiKeysOnly: true,
          ),
        ),
      );
      return;
    }
    final query = <String, String>{...module.query};
    if (module.requiresVenue && _venueId != null) {
      query['venueId'] = _venueId!;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ApiRecordsScreen(
          title: module.title,
          path: module.path,
          session: widget.session,
          query: query,
          emptyMessage: module.emptyMessage,
          supportsCrud: module.supportsCrud,
        ),
      ),
    );
  }
}

class TenantOverviewTab extends StatelessWidget {
  const TenantOverviewTab({
    super.key,
    required this.session,
    required this.venueId,
    required this.venueName,
    required this.venueError,
    required this.onRefresh,
    required this.onOpenModule,
    this.api,
  });

  final MobileSession session;
  final String? venueId;
  final String venueName;
  final String? venueError;
  final Future<void> Function() onRefresh;
  final ValueChanged<ModuleSpec> onOpenModule;
  final HospitalityApi? api;

  Future<String> _count(
    String path, {
    Map<String, String> query = const {},
  }) async {
    final selectedVenueId = venueId;
    if (selectedVenueId == null) {
      throw const ApiFailure('Select a venue to load dashboard counts.');
    }
    final payload = await (api ?? hospitalityApi).getJson(
      path,
      principal: ApiPrincipal.tenant,
      tenant: session.tenant,
      query: {'venueId': selectedVenueId, ...query},
    );
    if (payload is Map) {
      final count = payload['count'] ?? payload['totalCount'];
      if (count is num) return count.toString();
      if (payload['items'] is List) {
        return (payload['items'] as List).length.toString();
      }
    }
    if (payload is List) return payload.length.toString();
    return '0';
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: onRefresh,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(
        MobileSpacing.sectionTop,
        MobileSpacing.mdLarge,
        MobileSpacing.sectionTop,
        MobileSpacing.xl,
      ),
      children: [
        Text(
          _welcomeName(session.email),
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: enamel,
            fontWeight: FontWeight.w800,
            letterSpacing: MobileTypography.headingLetterSpacing,
          ),
        ),
        const SizedBox(height: MobileSpacing.tight),
        Text(
          _todayLabel(),
          style: const TextStyle(color: MobilePalette.mutedText),
        ),
        const SizedBox(height: MobileSpacing.sectionTop),
        _WorkspaceStatus(
          error: venueError,
          venueName: venueId == null ? null : venueName,
          onRetry: onRefresh,
        ),
        const SizedBox(height: MobileSpacing.lg),
        const _SectionLabel('AT A GLANCE'),
        const SizedBox(height: MobileSpacing.buttonVertical),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth > 540 ? 4 : 2;
            return GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: columns == 2 ? 1.8 : 1.55,
              children: [
                _MetricTile(
                  label: 'Orders',
                  icon: Icons.receipt_long_outlined,
                  future: _count(
                    'orders',
                    query: const {'page': '1', 'pageSize': '1'},
                  ),
                ),
                _MetricTile(
                  label: 'Reservations',
                  icon: Icons.event_available_outlined,
                  future: _count(
                    'reservations',
                    query: const {'page': '1', 'pageSize': '1'},
                  ),
                ),
                _MetricTile(
                  label: 'Team members',
                  icon: Icons.groups_outlined,
                  future: _count(
                    'staff-members',
                    query: const {'page': '1', 'pageSize': '1'},
                  ),
                ),
                _MetricTile(
                  label: 'Low stock',
                  icon: Icons.inventory_2_outlined,
                  future: _count('reports/low-stock'),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: MobileSpacing.lgPlus),
        const _SectionLabel('NEXT ACTIONS'),
        const SizedBox(height: MobileSpacing.buttonVertical),
        _ActionRow(
          icon: Icons.receipt_long_outlined,
          title: 'Review orders',
          subtitle: 'Open the order queue and update service',
          onTap: () => onOpenModule(_moduleByTitle('Orders')),
        ),
        const SizedBox(height: MobileSpacing.xs),
        _ActionRow(
          icon: Icons.calendar_month_outlined,
          title: 'View reservations',
          subtitle: 'Check bookings and upcoming arrivals',
          onTap: () => onOpenModule(_moduleByTitle('Reservations')),
        ),
        const SizedBox(height: MobileSpacing.xs),
        _ActionRow(
          icon: Icons.inventory_2_outlined,
          title: 'Check inventory',
          subtitle: 'Review stock, counts and suppliers',
          onTap: () => onOpenModule(_moduleByTitle('Inventory')),
        ),
        const SizedBox(height: MobileSpacing.sectionTop),
        Text(
          'Counts reflect the API response available to your account.',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: MobilePalette.mutedText),
        ),
      ],
    ),
  );
}

class _WorkspaceStatus extends StatelessWidget {
  const _WorkspaceStatus({
    required this.error,
    required this.venueName,
    required this.onRetry,
  });

  final String? error;
  final String? venueName;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    decoration: BoxDecoration(
      color: error == null
          ? MobilePalette.successSurfaceTint
          : MobilePalette.warningNoticeSurface,
      border: Border.all(
        color: error == null
            ? MobilePalette.successNoticeBorder
            : MobilePalette.warningNoticeBorder,
      ),
      borderRadius: BorderRadius.circular(MobileRadius.compactPlus),
    ),
    child: Row(
      children: [
        Icon(
          error == null ? Icons.info_outline : Icons.sync_problem_outlined,
          color: error == null ? MobilePalette.successText : enamel,
        ),
        const SizedBox(width: MobileSpacing.inline),
        Expanded(
          child: Text(
            error == null
                ? venueName == null
                      ? 'No venue selected · dashboard counts are unavailable'
                      : '$venueName · dashboard counts are scoped to this venue'
                : 'Venue data could not be loaded: $error',
            style: TextStyle(
              color: error == null ? MobilePalette.successText : ink,
              fontSize: MobileTypography.bodySmall,
              height: MobileTypography.bodyLineHeight,
            ),
          ),
        ),
        if (error != null)
          IconButton(
            tooltip: 'Retry',
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
          ),
      ],
    ),
  );
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.icon,
    required this.future,
  });

  final String label;
  final IconData icon;
  final Future<String> future;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.smPlus),
      child: FutureBuilder<String>(
        future: future,
        builder: (context, snapshot) {
          final value = snapshot.hasData
              ? snapshot.data!
              : snapshot.hasError
              ? '—'
              : '…';
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: indigo, size: MobileIconSize.smallPlus),
              Text(
                value,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                snapshot.hasError ? '$label · unavailable' : label,
                style: const TextStyle(
                  color: MobilePalette.mutedText,
                  fontSize: MobileTypography.caption,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          );
        },
      ),
    ),
  );
}

class TenantModulesTab extends StatefulWidget {
  const TenantModulesTab({
    super.key,
    required this.session,
    required this.venueId,
    required this.onOpenModule,
    this.title,
    this.moduleTitles,
  });

  final MobileSession session;
  final String? venueId;
  final ValueChanged<ModuleSpec> onOpenModule;
  final String? title;
  final Set<String>? moduleTitles;

  @override
  State<TenantModulesTab> createState() => _TenantModulesTabState();
}

class _TenantModulesTabState extends State<TenantModulesTab> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<ModuleSpec>>{};
    for (final module in tenantModules) {
      if (widget.moduleTitles != null &&
          !widget.moduleTitles!.contains(module.title)) {
        continue;
      }
      if (!module.title.toLowerCase().contains(_search.toLowerCase())) continue;
      groups.putIfAbsent(module.group, () => []).add(module);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        MobileSpacing.sectionTop,
        MobileSpacing.sectionTop,
        MobileSpacing.sectionTop,
        MobileSpacing.xl,
      ),
      children: [
        Text(
          widget.title ?? 'Work',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: enamel,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: MobileSpacing.xxs),
        const Text(
          'Choose a workspace. Access remains governed by your role and tenant plan.',
          style: TextStyle(
            color: MobilePalette.mutedText,
            height: MobileTypography.readableLineHeight,
          ),
        ),
        const SizedBox(height: MobileSpacing.mdCompact),
        TextField(
          onChanged: (value) => setState(() => _search = value),
          decoration: const InputDecoration(
            hintText: 'Find a module',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: MobileSpacing.fieldInset),
        for (final entry in groups.entries) ...[
          _SectionLabel(entry.key.toUpperCase()),
          const SizedBox(height: MobileSpacing.xsPlus),
          for (final module in entry.value) ...[
            _ActionRow(
              icon: module.icon,
              title: module.title,
              subtitle: module.subtitle,
              onTap: () => widget.onOpenModule(module),
            ),
            const SizedBox(height: MobileSpacing.xs),
          ],
          const SizedBox(height: MobileSpacing.fieldInset),
        ],
        if (groups.isEmpty)
          const _EmptyState(
            icon: Icons.search_off,
            title: 'No matching modules',
            detail: 'Try a different search term.',
          ),
      ],
    );
  }
}

class ModuleSpec {
  const ModuleSpec(
    this.title,
    this.group,
    this.path,
    this.subtitle,
    this.icon, {
    this.requiresVenue = false,
    this.supportsCrud = false,
    this.query = const {},
    this.emptyMessage = 'No records were returned.',
  });

  final String title;
  final String group;
  final String path;
  final String subtitle;
  final IconData icon;
  final bool requiresVenue;
  final bool supportsCrud;
  final Map<String, String> query;
  final String emptyMessage;
}

class _WorkflowPromptField {
  const _WorkflowPromptField(
    this.name,
    this.label, {
    this.keyboardType,
    this.initialValue = '',
    this.optional = false,
  });

  final String name;
  final String label;
  final TextInputType? keyboardType;
  final String initialValue;
  final bool optional;
}

const tenantModules = <ModuleSpec>[
  ModuleSpec(
    'Venues',
    'Workspace',
    'venues',
    'Venue details and operating settings',
    Icons.store_mall_directory_outlined,
    supportsCrud: true,
  ),
  ModuleSpec(
    'Orders',
    'Service',
    'orders?page=1&pageSize=50',
    'Point of sale and current orders',
    Icons.receipt_long_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Kitchen',
    'Service',
    'kitchen/tickets?activeOnly=true',
    'Kitchen tickets and production',
    Icons.soup_kitchen_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Tables',
    'Service',
    'dining-tables',
    'Dining sections and tables',
    Icons.table_restaurant_outlined,
    requiresVenue: true,
    supportsCrud: true,
  ),
  ModuleSpec(
    'Dining sections',
    'Service',
    'dining-tables/sections',
    'Dining room and floor sections',
    Icons.grid_view_outlined,
    requiresVenue: true,
    supportsCrud: true,
  ),
  ModuleSpec(
    'Reservations',
    'Service',
    'reservations',
    'Bookings and availability',
    Icons.event_available_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Waitlist',
    'Service',
    'waitlist',
    'Guest queue and seating',
    Icons.format_list_numbered,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Deliveries',
    'Service',
    'deliveries',
    'Dispatch and delivery progress',
    Icons.delivery_dining_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Staff',
    'People',
    'staff-members?page=1&pageSize=50',
    'Team directory and roles',
    Icons.groups_outlined,
  ),
  ModuleSpec(
    'User access',
    'People',
    'auth/users',
    'Staff accounts and assigned roles',
    Icons.manage_accounts_outlined,
  ),
  ModuleSpec(
    'Shifts',
    'People',
    'operational-shifts',
    'Operational schedules',
    Icons.calendar_month_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Shift assignments',
    'People',
    'shift-assignments?page=1&pageSize=50',
    'Assigned shifts',
    Icons.assignment_ind_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Shift swaps',
    'People',
    'shift-swaps',
    'Swap requests',
    Icons.swap_horiz,
  ),
  ModuleSpec(
    'Time off',
    'People',
    'time-off',
    'Leave requests',
    Icons.beach_access_outlined,
  ),
  ModuleSpec(
    'Time clock',
    'People',
    'time-clock',
    'Clock in, manage breaks and review entries',
    Icons.access_time,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Payroll',
    'People',
    'payroll/runs',
    'Payroll periods and runs',
    Icons.payments_outlined,
  ),
  ModuleSpec(
    'Menu',
    'Catalog & stock',
    'menu-items?page=1&pageSize=50',
    'Items offered by your venues',
    Icons.restaurant_menu,
    requiresVenue: true,
    supportsCrud: true,
  ),
  ModuleSpec(
    'Menu categories',
    'Catalog & stock',
    'menu-categories',
    'Menu organization',
    Icons.category_outlined,
    requiresVenue: true,
    supportsCrud: true,
  ),
  ModuleSpec(
    'Inventory',
    'Catalog & stock',
    'inventory-items',
    'Stock items and quantities',
    Icons.inventory_2_outlined,
    requiresVenue: true,
    supportsCrud: true,
  ),
  ModuleSpec(
    'Inventory categories',
    'Catalog & stock',
    'inventory-categories',
    'Organize stock items by venue',
    Icons.category_outlined,
    requiresVenue: true,
    supportsCrud: true,
  ),
  ModuleSpec(
    'Catalog imports',
    'Catalog & stock',
    'catalog-imports/preview',
    'Validate and apply a CSV import',
    Icons.upload_file_outlined,
  ),
  ModuleSpec(
    'Inventory counts',
    'Catalog & stock',
    'inventory-counts',
    'Stocktake records',
    Icons.fact_check_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Cost control',
    'Catalog & stock',
    'inventory-cost-control/locations',
    'Recipes, costs and valuation',
    Icons.price_check_outlined,
  ),
  ModuleSpec(
    'Suppliers',
    'Catalog & stock',
    'suppliers',
    'Supplier directory and procurement',
    Icons.local_shipping_outlined,
  ),
  ModuleSpec(
    'Purchase orders',
    'Catalog & stock',
    'suppliers/purchase-orders',
    'Supplier purchase orders and receiving',
    Icons.shopping_cart_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Requisitions',
    'Catalog & stock',
    'suppliers/requisitions',
    'Request inventory and manage approvals',
    Icons.fact_check_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Procurement policies',
    'Catalog & stock',
    'suppliers/approval-rules',
    'Approval thresholds and delegations',
    Icons.rule_outlined,
  ),
  ModuleSpec(
    'Finance',
    'Business',
    'finance/accounts',
    'Accounts and financial workflows',
    Icons.account_balance_outlined,
  ),
  ModuleSpec(
    'Payments',
    'Business',
    'payments',
    'Payment and settlement records',
    Icons.credit_card_outlined,
  ),
  ModuleSpec(
    'Tax rates',
    'Business',
    'tax-rates',
    'Configured taxes',
    Icons.percent_outlined,
  ),
  ModuleSpec(
    'Reports',
    'Business',
    'reports/saved-reports',
    'Saved and operational reports',
    Icons.analytics_outlined,
  ),
  ModuleSpec(
    'Audit logs',
    'Business',
    'audit-logs',
    'Tenant audit history',
    Icons.history,
  ),
  ModuleSpec(
    'Customers',
    'Business',
    'customers?page=1&pageSize=50',
    'Customer directory',
    Icons.people_outline,
  ),
  ModuleSpec(
    'Communications',
    'Business',
    'customer-communications/campaigns',
    'Customer messages',
    Icons.mark_email_unread_outlined,
  ),
  ModuleSpec(
    'Gift cards',
    'Business',
    'gift-cards',
    'Gift card balances and activity',
    Icons.card_giftcard,
  ),
  ModuleSpec(
    'Loyalty',
    'Business',
    'loyalty/programs',
    'Rewards program setup',
    Icons.loyalty_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Promotions',
    'Business',
    'promotions',
    'Offers and campaigns',
    Icons.local_offer_outlined,
  ),
  ModuleSpec(
    'Incentive eligibility',
    'Business',
    'incentive-eligibilities',
    'Promotions and loyalty eligibility',
    Icons.workspace_premium_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Multi-venue catalog',
    'Catalog & stock',
    'multi-venue/catalog/kpis',
    'Shared catalog KPIs and reporting scope',
    Icons.dashboard_customize_outlined,
  ),
  ModuleSpec(
    'Hotel PMS',
    'Business',
    'hotel/rooms',
    'Rooms, reservations and housekeeping',
    Icons.hotel_outlined,
  ),
  ModuleSpec(
    'Tourism',
    'Business',
    'tourism/dashboard',
    'Departures, bookings and operations',
    Icons.travel_explore,
  ),
  ModuleSpec(
    'Tourism partners',
    'Business',
    'tourism-partner/availability',
    'Partner availability and bookings',
    Icons.handshake_outlined,
  ),
  ModuleSpec(
    'Fleet',
    'Business',
    'fleet/vehicles',
    'Vehicles and trip operations',
    Icons.directions_car_outlined,
  ),
  ModuleSpec(
    'Automations',
    'Business',
    'automations',
    'Automated workflows',
    Icons.auto_awesome_outlined,
  ),
  ModuleSpec(
    'Subscription',
    'Business',
    'subscription',
    'Plan and billing details',
    Icons.receipt_outlined,
  ),
  ModuleSpec(
    'Meal booking',
    'Guest services',
    'meal-booking/orders',
    'Contract meal orders for today',
    Icons.soup_kitchen_outlined,
  ),
  ModuleSpec(
    'Meal plans',
    'Guest services',
    'meal-booking/plans',
    'Contract meal-plan schedules',
    Icons.calendar_view_week_outlined,
  ),
  ModuleSpec(
    'Meal schedules',
    'Guest services',
    'meal-booking/schedules',
    'Entity meal-plan assignments',
    Icons.schedule_outlined,
  ),
  ModuleSpec(
    'Meal types',
    'Guest services',
    'meal-booking/meal-types',
    'Available meal categories',
    Icons.dining_outlined,
  ),
  ModuleSpec(
    'Contract invoices',
    'Guest services',
    'meal-booking/entities',
    'Contract entity billing and invoices',
    Icons.receipt_long_outlined,
  ),
  ModuleSpec(
    'Storefront signups',
    'Guest services',
    'storefront/registrations',
    'Review storefront customer applications',
    Icons.person_add_alt_outlined,
    query: {'status': 'PendingApproval'},
  ),
  ModuleSpec(
    'Storefront dashboard',
    'Guest services',
    'storefront/admin/accounts',
    'Storefront customer account directory',
    Icons.storefront_outlined,
  ),
  ModuleSpec(
    'Storefront operations',
    'Guest services',
    'storefront/admin/accounts',
    'Inspect customer storefront activity',
    Icons.shopping_bag_outlined,
  ),
  ModuleSpec(
    'Storefront setup',
    'Guest services',
    'storefront/settings',
    'View storefront configuration',
    Icons.tune_outlined,
  ),
  ModuleSpec(
    'Storefront channels',
    'Guest services',
    'storefront/channels',
    'Venue marketplace connections and sync status',
    Icons.sync_alt_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'Transactions',
    'Business',
    'payment-accounts/transfers',
    'Payment account transfers',
    Icons.receipt_long_outlined,
    query: {'limit': '50'},
  ),
  ModuleSpec(
    'Payouts',
    'Business',
    'payment-accounts/payouts',
    'Tenant payout status',
    Icons.payments_outlined,
    query: {'limit': '50'},
  ),
  ModuleSpec(
    'Settlements',
    'Business',
    'payment-accounts/settlements',
    'Payment settlement records',
    Icons.account_balance_outlined,
    query: {'limit': '50'},
  ),
  ModuleSpec(
    'Integrations',
    'Administration',
    'webhooks',
    'Connected webhook integrations',
    Icons.webhook_outlined,
  ),
  ModuleSpec(
    'Notification templates',
    'Administration',
    'notification-templates',
    'Configured notification templates',
    Icons.mark_email_read_outlined,
  ),
  ModuleSpec(
    'Security',
    'Administration',
    'auth/mfa/status',
    'Multi-factor authentication status',
    Icons.security_outlined,
  ),
  ModuleSpec(
    'Settings',
    'Administration',
    'tax-rates',
    'Tenant tax configuration',
    Icons.settings_outlined,
    requiresVenue: true,
  ),
  ModuleSpec(
    'User profile',
    'Administration',
    'auth/me',
    'Your tenant account profile',
    Icons.account_circle_outlined,
  ),
  ModuleSpec(
    'API keys',
    'Administration',
    'api-keys',
    'Tenant API key access',
    Icons.key_outlined,
  ),
  ModuleSpec(
    'Payment accounts',
    'Administration',
    'payment-accounts',
    'Collection and payout account status',
    Icons.account_balance_wallet_outlined,
  ),
  ModuleSpec(
    'Notifications',
    'Administration',
    'notifications',
    'Inbox and delivery preferences',
    Icons.notifications_outlined,
  ),
];

ModuleSpec _moduleByTitle(String title) =>
    tenantModules.firstWhere((module) => module.title == title);

class TenantMoreTab extends StatelessWidget {
  const TenantMoreTab({
    super.key,
    required this.session,
    required this.venues,
    required this.venueId,
    required this.onSignOut,
  });

  final MobileSession session;
  final List<Map<String, dynamic>> venues;
  final String? venueId;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(
      MobileSpacing.sectionTop,
      MobileSpacing.sectionTop,
      MobileSpacing.sectionTop,
      MobileSpacing.xl,
    ),
    children: [
      Text(
        'More',
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: MobileSpacing.md),
      Card(
        child: ListTile(
          leading: const CircleAvatar(
            backgroundColor: MobilePalette.infoSurface,
            child: Icon(Icons.person_outline, color: indigo),
          ),
          title: Text(session.email),
          subtitle: Text('Tenant · ${session.tenant}'),
        ),
      ),
      const SizedBox(height: MobileSpacing.xsPlus),
      _ActionRow(
        icon: Icons.groups_outlined,
        title: 'Staff & scheduling',
        subtitle: 'Staff, shifts, time clock and leave',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => StaffManagementScreen(
              session: session,
              venues: venues,
              initialVenueId: venueId,
            ),
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.xsPlus),
      _ActionRow(
        icon: Icons.hotel_outlined,
        title: 'Hotel PMS',
        subtitle: 'Rooms, guests, housekeeping and night audit',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => HotelPmsScreen(session: session)),
        ),
      ),
      const SizedBox(height: MobileSpacing.xsPlus),
      _ActionRow(
        icon: Icons.storefront_outlined,
        title: 'Storefront',
        subtitle: 'Dashboard, signups, setup and sales channels',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => StorefrontRegistrationsScreen(session: session),
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.xsPlus),
      _ActionRow(
        icon: Icons.security_outlined,
        title: 'Security',
        subtitle: 'MFA, linked providers and account protection',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => SecurityScreen(session: session)),
        ),
      ),
      const SizedBox(height: MobileSpacing.xsPlus),
      _ActionRow(
        icon: Icons.manage_accounts_outlined,
        title: 'Users & access',
        subtitle: 'Users, invitations, roles and permissions',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => UserAccessScreen(session: session)),
        ),
      ),
      const SizedBox(height: MobileSpacing.xsPlus),
      _ActionRow(
        icon: Icons.settings_outlined,
        title: 'Management',
        subtitle: 'Venues, integrations and business settings',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ApiRecordsScreen(
              title: 'Venues',
              path: 'venues',
              session: session,
              supportsCrud: true,
            ),
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.xsPlus),
      _ActionRow(
        icon: Icons.notifications_outlined,
        title: 'Notifications',
        subtitle: 'Inbox and delivery preferences',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => NotificationsScreen(session: session),
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.xsPlus),
      _ActionRow(
        icon: Icons.receipt_outlined,
        title: 'Subscription',
        subtitle: 'Plan, billing and module access',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SubscriptionScreen(session: session),
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.xsPlus),
      _ActionRow(
        icon: Icons.credit_card_outlined,
        title: 'Payment accounts',
        subtitle: 'Configured collection and payout accounts',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PaymentsScreen(
              session: session,
              initialTab: 0,
              accountManagement: true,
            ),
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.xsPlus),
      _ActionRow(
        icon: Icons.webhook_outlined,
        title: 'Webhooks & API keys',
        subtitle: 'View connected API access',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ApiRecordsScreen(
              title: 'Webhooks',
              path: 'webhooks',
              session: session,
            ),
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.xsPlus),
      _ActionRow(
        icon: Icons.logout,
        title: 'Sign out',
        subtitle: 'End this tenant session on this device',
        onTap: onSignOut,
      ),
      const SizedBox(height: MobileSpacing.lg),
      const _ApiEnvironmentNote(),
    ],
  );
}

String _formatShiftStart(String? value) {
  final date = value == null ? null : DateTime.tryParse(value)?.toLocal();
  if (date == null) return 'time unavailable';
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  final period = date.hour < 12 ? 'AM' : 'PM';
  return '${date.month}/${date.day} · $hour:$minute $period';
}

class ApiRecordsScreen extends StatefulWidget {
  const ApiRecordsScreen({
    super.key,
    required this.title,
    required this.path,
    required this.session,
    this.query = const {},
    this.supportsCrud = false,
    this.emptyMessage = 'No records were returned.',
  });

  final String title;
  final String path;
  final MobileSession session;
  final Map<String, String> query;
  final bool supportsCrud;
  final String emptyMessage;

  @override
  State<ApiRecordsScreen> createState() => _ApiRecordsScreenState();
}

class _ApiRecordsScreenState extends State<ApiRecordsScreen> {
  late Future<List<Map<String, dynamic>>> _records;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _records = _load();
  }

  @override
  void didUpdateWidget(covariant ApiRecordsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.session.tenant != widget.session.tenant ||
        oldWidget.query != widget.query ||
        oldWidget.supportsCrud != widget.supportsCrud) {
      _searchQuery = '';
      _records = _load();
    }
  }

  Future<List<Map<String, dynamic>>> _load() => hospitalityApi.getRows(
    widget.path,
    principal: widget.session.principal,
    tenant: widget.session.tenant,
    query: widget.query,
  );

  Future<void> _refresh() async {
    setState(() => _records = _load());
    await _records;
  }

  Future<void> _editRecord([Map<String, dynamic>? record]) async {
    final dedicated = await _promptDedicatedRecord(record);
    if (dedicated != null) {
      try {
        if (record == null) {
          await hospitalityApi.postJson(
            widget.path.split('?').first,
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
            body: dedicated,
          );
        } else {
          final id = _stringValue(record, ['id', 'recordId']);
          if (id == null) {
            throw const ApiFailure(
              'This record does not expose an editable ID.',
            );
          }
          await hospitalityApi.putJson(
            '${widget.path.split('?').first}/$id',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
            body: dedicated,
          );
        }
        if (!mounted) return;
        _showMessage(
          context,
          record == null ? 'Record created.' : 'Record saved.',
        );
        await _refresh();
      } on ApiFailure catch (error) {
        if (mounted) _showMessage(context, error.message);
      }
      return;
    }
    if (!mounted) return;

    final initial = record == null
        ? '{}'
        : const JsonEncoder.withIndent('  ').convert(record);
    final controller = TextEditingController(text: initial);
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(record == null ? 'Create record' : 'Edit record'),
        content: SizedBox(
          width: MobileLayout.dialogMaxWidth,
          child: TextField(
            controller: controller,
            keyboardType: TextInputType.multiline,
            maxLines: 16,
            decoration: const InputDecoration(
              labelText: 'JSON payload',
              alignLabelWithHint: true,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(record == null ? 'Create' : 'Save'),
          ),
        ],
      ),
    );
    if (saved != true) {
      controller.dispose();
      return;
    }
    try {
      final payload = jsonDecode(controller.text);
      controller.dispose();
      if (payload is! Map) {
        throw const ApiFailure('The payload must be a JSON object.');
      }
      final body = Map<String, dynamic>.from(payload);
      if (record == null) {
        final selectedVenueId = widget.query['venueId'];
        if (selectedVenueId != null &&
            !body.containsKey('venueId') &&
            !body.containsKey('VenueId')) {
          body['venueId'] = selectedVenueId;
        }
        final createPath = widget.path.split('?').first;
        await hospitalityApi.postJson(
          createPath,
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: body,
        );
      } else {
        final id = _stringValue(record, ['id', 'recordId']);
        if (id == null) {
          throw const ApiFailure('This record does not expose an editable ID.');
        }
        await hospitalityApi.putJson(
          '${widget.path.split('?').first}/$id',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: body,
        );
      }
      if (!mounted) return;
      _showMessage(
        context,
        record == null ? 'Record created.' : 'Record saved.',
      );
      await _refresh();
    } on ApiFailure catch (error) {
      if (mounted) _showMessage(context, error.message);
    } on FormatException catch (_) {
      if (mounted) _showMessage(context, 'Enter valid JSON.');
    }
  }

  Future<void> _deleteRecord(Map<String, dynamic> record) async {
    final id = _stringValue(record, ['id', 'recordId']);
    if (id == null) {
      _showMessage(context, 'This record does not expose a deletable ID.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete record'),
        content: const Text('Delete this record permanently?'),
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
    try {
      await hospitalityApi.deleteJson(
        '${widget.path.split('?').first}/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (!mounted) return;
      _showMessage(context, 'Record deleted.');
      await _refresh();
    } on ApiFailure catch (error) {
      if (mounted) _showMessage(context, error.message);
    }
  }

  Future<Map<String, dynamic>?> _promptDedicatedRecord(
    Map<String, dynamic>? record,
  ) async {
    final venueId = widget.query['venueId'];
    final values = switch (widget.title) {
      'Venues' => await _promptFields(
        record == null ? 'Create venue' : 'Edit venue',
        [
          _WorkflowPromptField(
            'name',
            'Venue name',
            initialValue: _stringValue(record ?? {}, ['name']) ?? '',
          ),
          _WorkflowPromptField(
            'venueType',
            'Venue type',
            initialValue: _stringValue(record ?? {}, ['venueType']) ?? '',
          ),
          _WorkflowPromptField(
            'timeZone',
            'Time zone',
            initialValue: _stringValue(record ?? {}, ['timeZone']) ?? '',
            optional: true,
          ),
        ],
      ),
      'Inventory' => await _promptFields(
        record == null ? 'Add inventory item' : 'Edit inventory item',
        [
          _WorkflowPromptField(
            'name',
            'Item name',
            initialValue: _stringValue(record ?? {}, ['name']) ?? '',
          ),
          _WorkflowPromptField(
            'unit',
            'Stock unit',
            initialValue: _stringValue(record ?? {}, ['unit']) ?? '',
          ),
          _WorkflowPromptField(
            'reorderThreshold',
            'Reorder threshold',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            initialValue:
                _stringValue(record ?? {}, ['reorderThreshold']) ?? '',
          ),
          _WorkflowPromptField(
            'unitCost',
            'Unit cost',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            initialValue: _stringValue(record ?? {}, ['unitCost']) ?? '',
            optional: true,
          ),
          _WorkflowPromptField(
            'sku',
            'SKU',
            initialValue: _stringValue(record ?? {}, ['sku']) ?? '',
            optional: true,
          ),
        ],
      ),
      'Inventory categories' => await _promptFields(
        record == null
            ? 'Create inventory category'
            : 'Edit inventory category',
        [
          _WorkflowPromptField(
            'name',
            'Category name',
            initialValue: _stringValue(record ?? {}, ['name']) ?? '',
          ),
        ],
      ),
      'Menu' => await _promptFields(
        record == null ? 'Add menu item' : 'Edit menu item',
        [
          _WorkflowPromptField(
            'name',
            'Item name',
            initialValue: _stringValue(record ?? {}, ['name']) ?? '',
          ),
          _WorkflowPromptField(
            'description',
            'Description',
            initialValue: _stringValue(record ?? {}, ['description']) ?? '',
            optional: true,
          ),
          _WorkflowPromptField(
            'category',
            'Category',
            initialValue: _stringValue(record ?? {}, ['category']) ?? '',
            optional: true,
          ),
          _WorkflowPromptField(
            'price',
            'Price',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            initialValue: _stringValue(record ?? {}, ['price']) ?? '',
          ),
          _WorkflowPromptField(
            'sku',
            'SKU',
            initialValue: _stringValue(record ?? {}, ['sku']) ?? '',
            optional: true,
          ),
        ],
      ),
      'Menu categories' => await _promptFields(
        record == null ? 'Create menu category' : 'Edit menu category',
        [
          _WorkflowPromptField(
            'name',
            'Category name',
            initialValue: _stringValue(record ?? {}, ['name']) ?? '',
          ),
          _WorkflowPromptField(
            'displayOrder',
            'Display order',
            keyboardType: TextInputType.number,
            initialValue: _stringValue(record ?? {}, ['displayOrder']) ?? '',
          ),
        ],
      ),
      _ => null,
    };
    if (values == null) return null;

    final body = <String, dynamic>{};
    if (widget.title == 'Venues') {
      final name = values['name'];
      final venueType = values['venueType'];
      if (name == null ||
          name.isEmpty ||
          venueType == null ||
          venueType.isEmpty) {
        if (mounted) {
          _showMessage(context, 'Enter a venue name and venue type.');
        }
        return null;
      }
      body
        ..['name'] = name
        ..['venueType'] = venueType;
      if (values['timeZone']?.isNotEmpty == true) {
        body['timeZone'] = values['timeZone'];
      }
    } else if (widget.title == 'Inventory') {
      final name = values['name'];
      final threshold = double.tryParse(values['reorderThreshold'] ?? '');
      final unitCost = double.tryParse(values['unitCost'] ?? '');
      final unit = values['unit'];
      if (name == null ||
          name.isEmpty ||
          unit == null ||
          unit.isEmpty ||
          threshold == null ||
          threshold < 0) {
        if (mounted) {
          _showMessage(
            context,
            'Enter an item name, stock unit, and valid non-negative reorder threshold.',
          );
        }
        return null;
      }
      body
        ..['name'] = name
        ..['unit'] = unit
        ..['reorderThreshold'] = threshold;
      if (record == null && venueId != null) body['venueId'] = venueId;
      if (unitCost != null) body['unitCost'] = unitCost;
      if (values['sku']?.isNotEmpty == true) body['sku'] = values['sku'];
    } else if (widget.title == 'Inventory categories') {
      final name = values['name'];
      if (name == null || name.isEmpty) {
        if (mounted) _showMessage(context, 'Enter a category name.');
        return null;
      }
      body['name'] = name;
      if (record == null && venueId != null) body['venueId'] = venueId;
    } else if (widget.title == 'Menu') {
      final name = values['name'];
      final price = double.tryParse(values['price'] ?? '');
      if (name == null || name.isEmpty || price == null || price < 0) {
        if (mounted) {
          _showMessage(context, 'Enter an item name and a valid price.');
        }
        return null;
      }
      body
        ..['name'] = name
        ..['price'] = price;
      if (record == null && venueId != null) body['venueId'] = venueId;
      if (values['description']?.isNotEmpty == true) {
        body['description'] = values['description'];
      }
      if (values['category']?.isNotEmpty == true) {
        body['category'] = values['category'];
      }
      if (values['sku']?.isNotEmpty == true) body['sku'] = values['sku'];
    } else if (widget.title == 'Menu categories') {
      final name = values['name'];
      final displayOrder = int.tryParse(values['displayOrder'] ?? '');
      if (name == null || name.isEmpty || displayOrder == null) {
        if (mounted) {
          _showMessage(context, 'Enter a category name and display order.');
        }
        return null;
      }
      body
        ..['name'] = name
        ..['displayOrder'] = displayOrder;
      if (record == null && venueId != null) body['venueId'] = venueId;
    }
    return body;
  }

  Future<Map<String, String>?> _promptFields(
    String title,
    List<_WorkflowPromptField> fields,
  ) async {
    final controllers = {
      for (final field in fields)
        field.name: TextEditingController(text: field.initialValue),
    };
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final field in fields)
                    Padding(
                      padding: const EdgeInsets.only(bottom: MobileSpacing.sm),
                      child: TextField(
                        controller: controllers[field.name],
                        keyboardType: field.keyboardType,
                        onChanged: (_) => setDialogState(() {}),
                        decoration: InputDecoration(
                          labelText: field.label,
                          helperText: field.optional ? 'Optional' : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed:
                    fields.any(
                      (field) =>
                          !field.optional &&
                          controllers[field.name]!.text.trim().isEmpty,
                    )
                    ? null
                    : () => Navigator.pop(context, true),
                child: const Text('Continue'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || saved != true) return null;
      return {
        for (final field in fields)
          if (controllers[field.name]!.text.trim().isNotEmpty)
            field.name: controllers[field.name]!.text.trim(),
      };
    } finally {
      for (final controller in controllers.values) {
        controller.dispose();
      }
    }
  }

  Future<Map<String, dynamic>?> _promptInventoryCountLine() async {
    try {
      final items = await hospitalityApi.getRows(
        'inventory-items?page=1&pageSize=100',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: widget.query,
      );
      final countableItems = items
          .where((item) => _stringValue(item, ['id']) != null)
          .toList();
      if (!mounted) return null;
      if (countableItems.isEmpty) {
        _showMessage(context, 'No inventory items are available to count.');
        return null;
      }

      String? selectedId;
      final quantity = TextEditingController();
      try {
        return await showDialog<Map<String, dynamic>>(
          context: context,
          builder: (context) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Text('Record inventory count'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Inventory item',
                    ),
                    items: [
                      for (final item in countableItems)
                        DropdownMenuItem(
                          value: _stringValue(item, ['id']),
                          child: Text(
                            _stringValue(item, ['name']) ?? 'Unnamed item',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => selectedId = value),
                  ),
                  const SizedBox(height: MobileSpacing.sm),
                  TextField(
                    controller: quantity,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Counted quantity',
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
                  onPressed: selectedId == null
                      ? null
                      : () {
                          final countedQuantity = double.tryParse(
                            quantity.text.trim(),
                          );
                          if (selectedId == null ||
                              countedQuantity == null ||
                              countedQuantity < 0) {
                            _showMessage(
                              context,
                              'Choose an item and enter a quantity of zero or more.',
                            );
                            return;
                          }
                          Navigator.pop(context, {
                            'inventoryItemId': selectedId,
                            'countedQuantity': countedQuantity,
                          });
                        },
                  child: const Text('Save count'),
                ),
              ],
            ),
          ),
        );
      } finally {
        quantity.dispose();
      }
    } on ApiFailure catch (error) {
      if (mounted) _showMessage(context, error.message);
      return null;
    } catch (error) {
      if (mounted) {
        _showMessage(context, 'Could not load inventory items: $error');
      }
      return null;
    }
  }

  Future<void> _startInventoryCount() async {
    final venueId = widget.query['venueId'];
    if (venueId == null) {
      _showMessage(context, 'Select a venue before starting a count.');
      return;
    }
    final values = await _promptFields('Start inventory count', const [
      _WorkflowPromptField('notes', 'Notes', optional: true),
    ]);
    if (!mounted || values == null) return;
    try {
      await hospitalityApi.postJson(
        'inventory-counts',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': venueId,
          'notes': values['notes'],
          'blindCount': false,
        },
      );
      if (!mounted) return;
      _showMessage(context, 'Inventory count started.');
      await _refresh();
    } on ApiFailure catch (error) {
      if (mounted) _showMessage(context, error.message);
    } catch (error) {
      if (mounted) _showMessage(context, 'Could not start count: $error');
    }
  }

  Future<void> _joinWaitlist() async {
    final venueId = widget.query['venueId'];
    if (venueId == null) {
      _showMessage(context, 'Select a venue before adding a guest.');
      return;
    }
    final values = await _promptFields('Add guest to waitlist', const [
      _WorkflowPromptField('customerName', 'Guest name'),
      _WorkflowPromptField(
        'customerPhone',
        'Phone number',
        keyboardType: TextInputType.phone,
        optional: true,
      ),
      _WorkflowPromptField(
        'partySize',
        'Party size',
        keyboardType: TextInputType.number,
      ),
      _WorkflowPromptField(
        'quotedWaitMinutes',
        'Quoted wait minutes',
        keyboardType: TextInputType.number,
        optional: true,
      ),
    ]);
    if (!mounted || values == null) return;
    final name = values['customerName']?.trim() ?? '';
    final partySize = int.tryParse(values['partySize'] ?? '');
    final quotedWait = values['quotedWaitMinutes'] == null
        ? null
        : int.tryParse(values['quotedWaitMinutes']!);
    if (name.isEmpty ||
        partySize == null ||
        partySize <= 0 ||
        (values['quotedWaitMinutes'] != null && quotedWait == null)) {
      _showMessage(context, 'Enter a guest name and valid party size/wait.');
      return;
    }
    try {
      await hospitalityApi.postJson(
        'waitlist',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': venueId,
          'customerName': name,
          'customerPhone': values['customerPhone'],
          'partySize': partySize,
          'quotedWaitMinutes': quotedWait,
        },
      );
      if (!mounted) return;
      _showMessage(context, 'Guest added to the waitlist.');
      await _refresh();
    } on ApiFailure catch (error) {
      if (mounted) _showMessage(context, error.message);
    } catch (error) {
      if (mounted) _showMessage(context, 'Could not add guest: $error');
    }
  }

  Future<void> _createModuleRecord() async {
    switch (widget.title) {
      case 'Shift assignments':
        await _createShiftAssignment();
        break;
      case 'Inventory counts':
        await _startInventoryCount();
        break;
      case 'Waitlist':
        await _joinWaitlist();
        break;
      default:
        await _editRecord();
    }
  }

  Future<void> _createShiftAssignment() async {
    final venueId = widget.query['venueId'];
    if (venueId == null) {
      _showMessage(context, 'Select a venue before assigning a shift.');
      return;
    }

    try {
      final results = await Future.wait([
        hospitalityApi.getRows(
          'staff-members?page=1&pageSize=100',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId},
        ),
        hospitalityApi.getRows(
          'operational-shifts?page=1&pageSize=100',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId},
        ),
      ]);
      if (!mounted) return;

      final activeStaff = results[0]
          .where(
            (member) =>
                (_stringValue(member, ['employmentStatus']) ?? '') ==
                    'Active' &&
                _stringValue(member, ['id']) != null,
          )
          .toList();
      final shifts = results[1]
          .where((shift) => _stringValue(shift, ['id']) != null)
          .toList();
      if (activeStaff.isEmpty) {
        _showMessage(context, 'Add an active staff profile before assigning.');
        return;
      }
      if (shifts.isEmpty) {
        _showMessage(
          context,
          'Create a shift template before assigning staff.',
        );
        return;
      }

      var staffId = _stringValue(activeStaff.first, ['id']);
      var shiftId = _stringValue(shifts.first, ['id']);
      final selected = await showDialog<(String, String)>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Assign a shift'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: staffId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Staff member'),
                  items: [
                    for (final member in activeStaff)
                      if (_stringValue(member, ['id']) case final id?)
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            '${_stringValue(member, ['firstName']) ?? ''} '
                                    '${_stringValue(member, ['lastName']) ?? ''}'
                                .trim(),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  ],
                  onChanged: (value) => setDialogState(() => staffId = value),
                ),
                const SizedBox(height: MobileSpacing.sm),
                DropdownButtonFormField<String>(
                  initialValue: shiftId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Shift template',
                  ),
                  items: [
                    for (final shift in shifts)
                      if (_stringValue(shift, ['id']) case final id?)
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            '${_stringValue(shift, ['label']) ?? 'Shift'} · '
                            '${_formatShiftStart(_stringValue(shift, ['startsAt']))}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  ],
                  onChanged: (value) => setDialogState(() => shiftId = value),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: staffId == null || shiftId == null
                    ? null
                    : () => Navigator.pop(context, (staffId!, shiftId!)),
                child: const Text('Assign'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || selected == null) return;

      final response = await hospitalityApi.postJson(
        'shift-assignments',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'staffMemberId': selected.$1, 'shiftId': selected.$2},
      );
      if (!mounted) return;
      final overtimeWarning =
          response is Map && response['overtimeWarning'] == true;
      _showMessage(
        context,
        overtimeWarning
            ? 'Shift assigned. Overtime warning detected.'
            : 'Shift assigned.',
      );
      await _refresh();
    } on ApiFailure catch (error) {
      if (mounted) _showMessage(context, error.message);
    } catch (error) {
      if (mounted) _showMessage(context, 'Could not assign shift: $error');
    }
  }

  Future<void> _runWorkflowAction(
    TenantWorkflowAction action,
    Map<String, dynamic> record,
  ) async {
    final id = _stringValue(record, ['id', 'ticketId', 'reservationId']);
    if (id == null) return;
    final body = Map<String, dynamic>.from(action.body);
    var path = action.path;
    switch (action.input) {
      case TenantWorkflowInput.none:
        break;
      case TenantWorkflowInput.diningTableId:
        final values = await _promptFields('Seat guests', [
          _WorkflowPromptField(
            'diningTableId',
            'Dining table ID',
            initialValue: _stringValue(record, ['diningTableId']) ?? '',
          ),
        ]);
        if (!mounted || values == null) return;
        final tableId = values['diningTableId'];
        if (tableId == null || tableId.isEmpty) {
          _showMessage(context, 'Enter a dining table ID.');
          return;
        }
        body['diningTableId'] = tableId;
        break;
      case TenantWorkflowInput.driverId:
        final values = await _promptFields('Assign delivery driver', const [
          _WorkflowPromptField('driverId', 'Driver ID'),
        ]);
        if (!mounted || values == null) return;
        final driverId = values['driverId'];
        if (driverId == null || driverId.isEmpty) {
          _showMessage(context, 'Enter a driver ID.');
          return;
        }
        body['driverId'] = driverId;
        break;
      case TenantWorkflowInput.stockQuantityAndReason:
        final values = await _promptFields('Update inventory stock', const [
          _WorkflowPromptField(
            'quantityDelta',
            'Quantity change (negative to remove stock)',
            keyboardType: TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
          ),
          _WorkflowPromptField('notes', 'Reason or notes'),
        ]);
        if (!mounted || values == null) return;
        final quantityDelta = double.tryParse(values['quantityDelta'] ?? '');
        if (quantityDelta == null ||
            quantityDelta == 0 ||
            (action.body['movementType'] == 'Received' && quantityDelta < 0) ||
            (values['notes']?.isNotEmpty != true)) {
          _showMessage(context, 'Enter a valid quantity change and reason.');
          return;
        }
        body['quantityDelta'] = quantityDelta;
        body['notes'] = values['notes'];
        break;
      case TenantWorkflowInput.stockWaste:
        final values = await _promptFields('Record inventory waste', const [
          _WorkflowPromptField(
            'quantity',
            'Quantity wasted',
            keyboardType: TextInputType.numberWithOptions(decimal: true),
          ),
          _WorkflowPromptField('reason', 'Reason'),
        ]);
        if (!mounted || values == null) return;
        final quantity = double.tryParse(values['quantity'] ?? '');
        if (quantity == null || quantity <= 0 || values['reason'] == null) {
          _showMessage(context, 'Enter a positive quantity and reason.');
          return;
        }
        body['quantity'] = quantity;
        body['reason'] = values['reason'];
        break;
      case TenantWorkflowInput.inventoryCountLine:
        final values = await _promptInventoryCountLine();
        if (values == null) return;
        body['countedQuantity'] = values['countedQuantity'];
        path = '${action.path}/${values['inventoryItemId']}';
        break;
    }
    try {
      if (action.method == 'PUT') {
        await hospitalityApi.putJson(
          path,
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: body,
        );
      } else {
        await hospitalityApi.postJson(
          path,
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: body,
        );
      }
      if (!mounted) return;
      _showMessage(context, '${action.label} completed.');
      await _refresh();
    } on ApiFailure catch (error) {
      if (mounted) _showMessage(context, error.message);
    } catch (error) {
      if (mounted) {
        _showMessage(
          context,
          'Could not ${action.label.toLowerCase()}: $error',
        );
      }
    }
  }

  Future<void> _showRecordDetails(Map<String, dynamic> record) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: FractionallySizedBox(
            heightFactor: 0.82,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                MobileSpacing.lg,
                MobileSpacing.sm,
                MobileSpacing.lg,
                MobileSpacing.xl,
              ),
              children: [
                Center(
                  child: Container(
                    width: MobileLayout.bottomSheetHandleWidth,
                    height: MobileLayout.bottomSheetHandleHeight,
                    decoration: BoxDecoration(
                      color: line,
                      borderRadius: BorderRadius.circular(MobileRadius.compact),
                    ),
                  ),
                ),
                const SizedBox(height: MobileSpacing.md),
                Text(
                  _stringValue(record, [
                        'name',
                        'displayName',
                        'orderNumber',
                        'reference',
                        'title',
                        'email',
                      ]) ??
                      widget.title,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: enamel,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: MobileSpacing.fieldInset),
                for (final field in record.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: MobileSpacing.compact,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _label(field.key),
                          style: const TextStyle(
                            color: MobilePalette.mutedText,
                            fontSize: MobileTypography.bodySmall,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: MobileSpacing.tight),
                        SelectableText(
                          field.value is Map || field.value is List
                              ? const JsonEncoder.withIndent(
                                  '  ',
                                ).convert(field.value)
                              : _displayValue(field.value),
                          style: const TextStyle(
                            color: ink,
                            height: MobileTypography.bodyLineHeight,
                          ),
                        ),
                        const Divider(height: MobileSpacing.fieldInset),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _records,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const _ScrollableMessage(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _ScrollableMessage(
              child: _ErrorPanel(
                title: 'Could not load ${widget.title.toLowerCase()}',
                detail: snapshot.error.toString(),
                onRetry: _refresh,
              ),
            );
          }
          final records = snapshot.data ?? [];
          final normalizedQuery = _searchQuery.trim().toLowerCase();
          final visibleRecords = normalizedQuery.isEmpty
              ? records
              : records
                    .where(
                      (record) => record.values.any(
                        (value) => _displayValue(
                          value,
                        ).toLowerCase().contains(normalizedQuery),
                      ),
                    )
                    .toList();
          if (records.isEmpty) {
            return _ScrollableMessage(
              child: _EmptyState(
                icon: Icons.inbox_outlined,
                title: 'Nothing to show yet',
                detail: widget.emptyMessage,
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(MobileSpacing.md),
            children: [
              TextField(
                onChanged: (value) => setState(() => _searchQuery = value),
                decoration: InputDecoration(
                  hintText: 'Search ${widget.title.toLowerCase()}',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchQuery.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () => setState(() => _searchQuery = ''),
                          icon: const Icon(Icons.close),
                        ),
                ),
              ),
              const SizedBox(height: MobileSpacing.sm),
              if (visibleRecords.isEmpty)
                const _EmptyState(
                  icon: Icons.search_off,
                  title: 'No matching records',
                  detail: 'Try a different search term.',
                )
              else
                for (var index = 0; index < visibleRecords.length; index++) ...[
                  if (index > 0) const SizedBox(height: MobileSpacing.xs),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap:
                          widget.session.principal == ApiPrincipal.tenant &&
                              widget.supportsCrud
                          ? () => _editRecord(visibleRecords[index])
                          : () => _showRecordDetails(visibleRecords[index]),
                      child: Padding(
                        padding: const EdgeInsets.only(
                          bottom: MobileSpacing.xs,
                        ),
                        child: Column(
                          children: [
                            _RecordCard(
                              record: visibleRecords[index],
                              index: index,
                            ),
                            if (widget.session.principal ==
                                    ApiPrincipal.tenant &&
                                widget.supportsCrud)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: MobileSpacing.fieldInset,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton(
                                      onPressed: () =>
                                          _editRecord(visibleRecords[index]),
                                      child: const Text('Edit'),
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          _deleteRecord(visibleRecords[index]),
                                      child: const Text('Delete'),
                                    ),
                                  ],
                                ),
                              ),
                            if (widget.session.principal ==
                                    ApiPrincipal.tenant &&
                                tenantWorkflowActions(
                                  widget.title,
                                  visibleRecords[index],
                                ).isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: MobileSpacing.sm,
                                ),
                                child: Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: MobileSpacing.xxsPlus,
                                  children: [
                                    for (final action in tenantWorkflowActions(
                                      widget.title,
                                      visibleRecords[index],
                                    ))
                                      TextButton(
                                        onPressed: () => _runWorkflowAction(
                                          action,
                                          visibleRecords[index],
                                        ),
                                        child: Text(action.label),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
            ],
          );
        },
      ),
    ),
    floatingActionButton:
        widget.session.principal == ApiPrincipal.tenant &&
            (widget.supportsCrud ||
                widget.title == 'Inventory counts' ||
                widget.title == 'Waitlist' ||
                widget.title == 'Shift assignments')
        ? FloatingActionButton.extended(
            onPressed: _createModuleRecord,
            icon: const Icon(Icons.add),
            label: Text(switch (widget.title) {
              'Inventory counts' => 'Start count',
              'Waitlist' => 'Add guest',
              'Shift assignments' => 'Assign shift',
              _ => 'Create',
            }),
          )
        : null,
  );
}

class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.record, required this.index});

  final Map<String, dynamic> record;
  final int index;

  @override
  Widget build(BuildContext context) {
    final title =
        _stringValue(record, [
          'name',
          'displayName',
          'orderNumber',
          'reference',
          'title',
          'email',
        ]) ??
        'Record ${index + 1}';
    final status = _stringValue(record, [
      'status',
      'orderStatus',
      'paymentStatus',
    ]);
    final visible = record.entries
        .where(
          (entry) =>
              entry.value != null &&
              entry.value is! Map &&
              entry.value is! List,
        )
        .where((entry) => entry.key.toLowerCase() != 'id')
        .take(3)
        .toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.fieldInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                      fontSize: MobileTypography.bodyLarge,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (status != null) ...[
                  const SizedBox(width: MobileSpacing.xs),
                  _StatusChip(status),
                ],
              ],
            ),
            if (visible.isNotEmpty) ...[
              const SizedBox(height: MobileSpacing.xs),
              for (final field in visible)
                Padding(
                  padding: const EdgeInsets.only(top: MobileSpacing.tight),
                  child: Text(
                    '${_label(field.key)}: ${_displayValue(field.value)}',
                    style: const TextStyle(
                      color: MobilePalette.alternateNeutralText,
                      fontSize: MobileTypography.bodySmall,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class CustomerShell extends StatefulWidget {
  const CustomerShell({super.key, this.initialTenant});

  final String? initialTenant;

  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

class _CustomerShellState extends State<CustomerShell> {
  int _tab = 0;
  String? _tenant;
  MobileSession? _session;
  bool _restoring = true;
  String? _restoreError;

  @override
  void initState() {
    super.initState();
    if (widget.initialTenant != null && widget.initialTenant!.isNotEmpty) {
      _tenant = widget.initialTenant;
      hospitalityApi.saveTenant(ApiPrincipal.customer, widget.initialTenant!);
    }
    _restoreCustomer();
  }

  Future<void> _restoreCustomer() async {
    String? tenant;
    MobileSession? session;
    String? restoreError;
    try {
      tenant = await hospitalityApi.savedTenant(ApiPrincipal.customer);
      if ((tenant == null || tenant.isEmpty) &&
          widget.initialTenant != null &&
          widget.initialTenant!.isNotEmpty) {
        tenant = widget.initialTenant;
      }
      if (tenant != null && tenant.isNotEmpty) {
        final token = await hospitalityApi.accessToken(
          ApiPrincipal.customer,
          tenant,
        );
        if (token != null) {
          final me = await hospitalityApi.getJson(
            'storefront/auth/me',
            principal: ApiPrincipal.customer,
            tenant: tenant,
          );
          session = MobileSession(
            principal: ApiPrincipal.customer,
            tenant: tenant,
            email: _stringValue(me, ['email']) ?? '',
          );
        }
      }
    } catch (error) {
      restoreError = 'Could not restore your customer session: $error';
    }
    if (!mounted) return;
    setState(() {
      _tenant = tenant;
      _session = session;
      _restoring = false;
      _restoreError = restoreError;
    });
  }

  Future<void> _setTenant(String tenant) async {
    await hospitalityApi.saveTenant(ApiPrincipal.customer, tenant);
    if (mounted) setState(() => _tenant = tenant);
  }

  Future<void> _signIn() async {
    final tenant = _tenant;
    if (tenant == null || tenant.isEmpty) return;
    final session = await Navigator.of(context).push<MobileSession>(
      MaterialPageRoute(builder: (_) => CustomerSignInScreen(tenant: tenant)),
    );
    if (session != null && mounted) setState(() => _session = session);
  }

  Future<void> _signOut() async {
    final session = _session;
    if (session != null) {
      await hospitalityApi.clearTokens(ApiPrincipal.customer, session.tenant);
    }
    if (mounted) setState(() => _session = null);
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      CustomerBrowseTab(
        tenant: _tenant,
        session: _session,
        onTenantSaved: _setTenant,
        onSignIn: _signIn,
      ),
      CustomerOrdersTab(tenant: _tenant, session: _session, onSignIn: _signIn),
      CustomerReservationsTab(
        tenant: _tenant,
        session: _session,
        onTenantSaved: _setTenant,
        onSignIn: _signIn,
      ),
      CustomerHotelToursTab(
        tenant: _tenant,
        session: _session,
        onSignIn: _signIn,
      ),
      CustomerAccountTab(
        tenant: _tenant,
        session: _session,
        restoring: _restoring,
        restoreError: _restoreError,
        onSignIn: _signIn,
        onSignOut: _signOut,
      ),
    ];
    return MobileNavigationScaffold(
      selectedIndex: _tab,
      onDestinationSelected: (index) => setState(() => _tab = index),
      body: IndexedStack(index: _tab, children: pages),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.restaurant_menu),
          label: 'Explore',
        ),
        NavigationDestination(
          icon: Icon(Icons.receipt_long_outlined),
          label: 'Orders',
        ),
        NavigationDestination(
          icon: Icon(Icons.event_outlined),
          label: 'Reservations',
        ),
        NavigationDestination(
          icon: Icon(Icons.travel_explore_outlined),
          label: 'Stay & tours',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          label: 'Account',
        ),
      ],
      appBar: AppBar(
        title: const Text('HospitalityOS'),
        leading: IconButton(
          tooltip: 'Choose app',
          onPressed: () => Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const WelcomeScreen()),
            (_) => false,
          ),
          icon: const Icon(Icons.arrow_back),
        ),
        actions: [
          IconButton(
            tooltip: 'Change restaurant',
            onPressed: () => setState(() {
              _tenant = null;
              _session = null;
              _tab = 0;
            }),
            icon: const Icon(Icons.storefront_outlined),
          ),
        ],
      ),
    );
  }
}

class CustomerBrowseTab extends StatefulWidget {
  const CustomerBrowseTab({
    super.key,
    required this.tenant,
    required this.session,
    required this.onTenantSaved,
    required this.onSignIn,
  });

  final String? tenant;
  final MobileSession? session;
  final ValueChanged<String> onTenantSaved;
  final Future<void> Function() onSignIn;

  @override
  State<CustomerBrowseTab> createState() => _CustomerBrowseTabState();
}

class _CustomerBrowseTabState extends State<CustomerBrowseTab> {
  final _tenantController = TextEditingController();
  final _searchController = TextEditingController();
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _menu = [];
  String? _selectedVenue;
  String? _selectedCategory;
  bool _loading = false;
  String? _error;
  final Map<String, int> _cart = {};

  @override
  void initState() {
    super.initState();
    _tenantController.text = widget.tenant ?? '';
    if (widget.tenant != null && widget.tenant!.isNotEmpty) {
      _loadStorefront(widget.tenant!);
    }
  }

  @override
  void didUpdateWidget(covariant CustomerBrowseTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tenant != oldWidget.tenant &&
        (widget.tenant == null || widget.tenant!.isEmpty)) {
      _tenantController.clear();
      _selectedVenue = null;
      _selectedCategory = null;
      _venues = [];
      _menu = [];
      _cart.clear();
      _error = null;
      _loading = false;
    } else if (widget.tenant != oldWidget.tenant &&
        widget.tenant != null &&
        widget.tenant!.isNotEmpty) {
      _tenantController.text = widget.tenant!;
      if (_venues.isEmpty) _loadStorefront(widget.tenant!);
    }
  }

  @override
  void dispose() {
    _tenantController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadStorefront(String tenant) async {
    final slug = tenant.trim();
    if (slug.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _menu = [];
      _venues = [];
      _selectedCategory = null;
      _searchController.clear();
      _cart.clear();
    });
    try {
      final results = await Future.wait([
        hospitalityApi.getJson(
          'storefront/tenant',
          principal: ApiPrincipal.customer,
          tenant: slug,
        ),
        hospitalityApi.getRows(
          'storefront/venues',
          principal: ApiPrincipal.customer,
          tenant: slug,
        ),
      ]);
      final venues = results[1] as List<Map<String, dynamic>>;
      final selected = venues.length == 1
          ? _stringValue(venues.first, ['id', 'venueId'])
          : null;
      if (!mounted) return;
      setState(() {
        _venues = venues;
        _selectedVenue = selected;
        _loading = false;
      });
      widget.onTenantSaved(slug);
      if (selected != null) await _loadMenu(slug, selected);
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.message;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not load this storefront: $error';
        });
      }
    }
  }

  Future<void> _discoverStorefronts() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await hospitalityApi.getRows(
        'marketplace/storefronts',
        principal: ApiPrincipal.customer,
        tenant: '',
        query: const {'page': '1', 'pageSize': '50'},
      );
      if (!mounted) return;
      setState(() => _loading = false);
      if (rows.isEmpty) {
        _showMessage(context, 'No online storefronts are available.');
        return;
      }
      final selected = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(
                  MobileSpacing.sectionTop,
                  MobileSpacing.md,
                  MobileSpacing.sectionTop,
                  MobileSpacing.xs,
                ),
                child: Text(
                  'Choose a storefront',
                  style: TextStyle(
                    color: enamel,
                    fontSize: MobileTypography.titleLarge,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              for (final row in rows)
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: MobilePalette.infoSurface,
                    child: Icon(Icons.storefront_outlined, color: indigo),
                  ),
                  title: Text(
                    _stringValue(row, ['name']) ?? 'Hospitality venue',
                  ),
                  subtitle: Text(_stringValue(row, ['subdomain']) ?? ''),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(
                    context,
                  ).pop(_stringValue(row, ['subdomain'])),
                ),
            ],
          ),
        ),
      );
      if (selected != null && selected.isNotEmpty) {
        await _loadStorefront(selected);
      }
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.message;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not discover storefronts: $error';
        });
      }
    }
  }

  Future<void> _loadMenu(String tenant, String venueId) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await hospitalityApi.getRows(
        'storefront/menu',
        principal: ApiPrincipal.customer,
        tenant: tenant,
        query: {'venueId': venueId, 'page': '1', 'pageSize': '50'},
      );
      if (mounted) {
        setState(() {
          _menu = rows;
          _loading = false;
        });
      }
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.message;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not load the menu: $error';
        });
      }
    }
  }

  Future<void> _openCart() async {
    if (_selectedVenue == null || _cart.isEmpty) return;
    var session = widget.session;
    if (session == null) {
      await widget.onSignIn();
      if (!mounted) return;
      session = widget.session;
    }
    if (session == null) {
      _showMessage(context, 'Sign in to place your order.');
      return;
    }
    final selectedItems = _menu
        .where((item) => _cart.containsKey(_stringValue(item, ['id'])))
        .toList();
    final placed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CustomerCheckoutScreen(
          tenant: session!.tenant,
          session: session,
          venueId: _selectedVenue!,
          items: selectedItems,
          quantities: Map.of(_cart),
        ),
      ),
    );
    if (placed == true && mounted) setState(_cart.clear);
  }

  @override
  Widget build(BuildContext context) {
    final tenant = widget.tenant;
    final categories =
        _menu
            .map((item) => _stringValue(item, ['category']))
            .whereType<String>()
            .where((category) => category.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final filtered = _menu.where((item) {
      final term = _searchController.text.toLowerCase().trim();
      final category = _stringValue(item, ['category']);
      if (_selectedCategory != null && category != _selectedCategory) {
        return false;
      }
      if (term.isEmpty) return true;
      final name = _stringValue(item, ['name'])?.toLowerCase() ?? '';
      final description =
          _stringValue(item, ['description'])?.toLowerCase() ?? '';
      return name.contains(term) || description.contains(term);
    }).toList();
    return Column(
      children: [
        if (tenant == null || tenant.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MobileSpacing.sectionTop,
              MobileSpacing.sectionTop,
              MobileSpacing.sectionTop,
              MobileSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _tenantController,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _loadStorefront(_tenantController.text),
                    decoration: const InputDecoration(
                      labelText: 'Restaurant code',
                      hintText: 'Enter the venue subdomain',
                      prefixIcon: Icon(Icons.storefront_outlined),
                    ),
                  ),
                ),
                const SizedBox(width: MobileSpacing.xs),
                IconButton.filled(
                  tooltip: 'Find restaurant',
                  onPressed: () => _loadStorefront(_tenantController.text),
                  icon: const Icon(Icons.arrow_forward),
                ),
              ],
            ),
          ),
        if (tenant == null || tenant.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MobileSpacing.sectionTop,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _discoverStorefronts,
                icon: const Icon(Icons.explore_outlined),
                label: const Text('Browse available storefronts'),
              ),
            ),
          ),
        if (_venues.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MobileSpacing.sectionTop,
              MobileSpacing.fieldInset,
              MobileSpacing.sectionTop,
              MobileSpacing.xs,
            ),
            child: DropdownButtonFormField<String>(
              initialValue: _selectedVenue,
              decoration: const InputDecoration(
                labelText: 'Choose a venue',
                prefixIcon: Icon(Icons.location_on_outlined),
              ),
              items: _venues
                  .map((venue) {
                    final id = _stringValue(venue, ['id', 'venueId']);
                    return DropdownMenuItem<String>(
                      value: id,
                      child: Text(
                        _stringValue(venue, ['name']) ?? 'Venue',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  })
                  .where((item) => item.value != null)
                  .toList(),
              onChanged: (value) {
                if (value == null || tenant == null) return;
                setState(() {
                  _selectedVenue = value;
                  _selectedCategory = null;
                  _searchController.clear();
                  _cart.clear();
                  _menu = [];
                });
                _loadMenu(tenant, value);
              },
            ),
          ),
        if (_menu.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MobileSpacing.sectionTop,
              MobileSpacing.xxsPlus,
              MobileSpacing.sectionTop,
              MobileSpacing.xs,
            ),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search the menu',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
        if (categories.isNotEmpty)
          SizedBox(
            height: MobileTouchTarget.minimum,
            child: ListView(
              padding: const EdgeInsets.symmetric(
                horizontal: MobileSpacing.sectionTop,
              ),
              scrollDirection: Axis.horizontal,
              children: [
                ChoiceChip(
                  label: const Text('All'),
                  selected: _selectedCategory == null,
                  onSelected: (_) => setState(() => _selectedCategory = null),
                ),
                for (final category in categories) ...[
                  const SizedBox(width: MobileSpacing.compact),
                  ChoiceChip(
                    label: Text(category),
                    selected: _selectedCategory == category,
                    onSelected: (_) =>
                        setState(() => _selectedCategory = category),
                  ),
                ],
              ],
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(MobileSpacing.md),
            child: _ErrorPanel(
              title: 'Storefront unavailable',
              detail: _error!,
              onRetry: tenant == null ? null : () => _loadStorefront(tenant),
            ),
          ),
        if (_loading)
          const LinearProgressIndicator(
            minHeight: MobileLayout.progressStrokeWidth,
          ),
        Expanded(
          child: _loading && _menu.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _menu.isEmpty && _error == null
              ? _ScrollableMessage(
                  child: _EmptyState(
                    icon: Icons.restaurant_menu,
                    title: tenant == null || tenant.isEmpty
                        ? 'Find a restaurant'
                        : 'Menu is not available',
                    detail: tenant == null || tenant.isEmpty
                        ? 'Enter the restaurant code from its website or invitation.'
                        : 'This venue has no available menu items right now.',
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    MobileSpacing.sectionTop,
                    MobileSpacing.xs,
                    MobileSpacing.sectionTop,
                    MobileSpacing.sectionTop,
                  ),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: MobileSpacing.xsPlus),
                  itemBuilder: (context, index) => _MenuItemCard(
                    item: filtered[index],
                    quantity:
                        _cart[_stringValue(filtered[index], ['id']) ?? ''] ?? 0,
                    onAdd: () {
                      final id = _stringValue(filtered[index], ['id']);
                      if (id == null) return;
                      setState(() => _cart[id] = (_cart[id] ?? 0) + 1);
                    },
                    onRemove: () {
                      final id = _stringValue(filtered[index], ['id']);
                      if (id == null) return;
                      setState(() {
                        final next = (_cart[id] ?? 0) - 1;
                        if (next <= 0) {
                          _cart.remove(id);
                        } else {
                          _cart[id] = next;
                        }
                      });
                    },
                  ),
                ),
        ),
        if (_cart.isNotEmpty)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                MobileSpacing.sectionTop,
                MobileSpacing.xs,
                MobileSpacing.sectionTop,
                MobileSpacing.buttonVertical,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _openCart,
                  icon: const Icon(Icons.shopping_bag_outlined),
                  label: Text(
                    'Review order · ${_cart.values.fold<int>(0, (a, b) => a + b)} items',
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _MenuItemCard extends StatelessWidget {
  const _MenuItemCard({
    required this.item,
    required this.quantity,
    required this.onAdd,
    required this.onRemove,
  });

  final Map<String, dynamic> item;
  final int quantity;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final name = _stringValue(item, ['name']) ?? 'Menu item';
    final description = _stringValue(item, ['description']);
    final price = item['price'];
    final currency = _stringValue(item, ['currencyCode']) ?? '';
    final photo = _stringValue(item, ['photoUrl']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _MenuPhoto(url: photo, name: name),
            const SizedBox(width: MobileSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (description != null && description.isNotEmpty) ...[
                    const SizedBox(height: MobileSpacing.tight),
                    Text(
                      description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: MobilePalette.mutedText,
                        fontSize: MobileTypography.bodySmall,
                      ),
                    ),
                  ],
                  const SizedBox(height: MobileSpacing.xs),
                  Text(
                    price is num
                        ? '$currency ${price.toStringAsFixed(2)}'
                        : currency,
                    style: const TextStyle(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: MobileSpacing.xxsPlus),
            quantity == 0
                ? IconButton.filledTonal(
                    tooltip: 'Add $name',
                    onPressed: onAdd,
                    icon: const Icon(Icons.add),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Remove one $name',
                        visualDensity: VisualDensity.compact,
                        onPressed: onRemove,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      Text(
                        '$quantity',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      IconButton(
                        tooltip: 'Add one $name',
                        visualDensity: VisualDensity.compact,
                        onPressed: onAdd,
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
          ],
        ),
      ),
    );
  }
}

class _MenuPhoto extends StatelessWidget {
  const _MenuPhoto({required this.url, required this.name});

  final String? url;
  final String name;

  @override
  Widget build(BuildContext context) {
    final uri = url == null ? null : Uri.tryParse(url!);
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(MobileRadius.tooltip),
        child: Image.network(
          uri.toString(),
          width: MobileLayout.menuPhotoSize,
          height: MobileLayout.menuPhotoSize,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _placeholder,
        ),
      );
    }
    return _placeholder;
  }

  Widget get _placeholder => Container(
    width: MobileLayout.menuPhotoSize,
    height: MobileLayout.menuPhotoSize,
    decoration: BoxDecoration(
      color: MobilePalette.infoSurface,
      borderRadius: BorderRadius.circular(MobileRadius.tooltip),
    ),
    child: Center(
      child: Text(
        name.isEmpty ? '•' : name.characters.first.toUpperCase(),
        style: const TextStyle(
          color: indigo,
          fontSize: MobileTypography.display,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}

class CustomerSignInScreen extends StatefulWidget {
  const CustomerSignInScreen({super.key, required this.tenant});

  final String tenant;

  @override
  State<CustomerSignInScreen> createState() => _CustomerSignInScreenState();
}

class _CustomerSignInScreenState extends State<CustomerSignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _code = TextEditingController();
  bool _register = false;
  bool _teamCode = false;
  bool _acceptedPolicies = false;
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_register && !_acceptedPolicies) {
      setState(
        () => _error = 'Accept the Terms and Privacy Policy to continue.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      Map<String, dynamic> response;
      if (_teamCode) {
        if (!_codeSent) {
          await hospitalityApi.postJson(
            'storefront/auth/team-login-code',
            principal: ApiPrincipal.customer,
            tenant: widget.tenant,
            authenticated: false,
            body: {'email': _email.text.trim()},
          );
          if (mounted) setState(() => _codeSent = true);
          return;
        }
        final result = await hospitalityApi.postJson(
          'storefront/auth/team-login-code/verify',
          principal: ApiPrincipal.customer,
          tenant: widget.tenant,
          authenticated: false,
          body: {'email': _email.text.trim(), 'code': _code.text.trim()},
        );
        if (result is! Map<String, dynamic>) {
          throw const ApiFailure(
            'The sign-in endpoint returned an invalid response.',
          );
        }
        response = result;
      } else if (_register) {
        final result = await hospitalityApi.postJson(
          'storefront/auth/register/checkout',
          principal: ApiPrincipal.customer,
          tenant: widget.tenant,
          authenticated: false,
          body: {
            'email': _email.text.trim(),
            'phone': _phone.text.trim(),
            'fullName': _name.text.trim(),
            'password': _password.text,
            'acceptedTerms': true,
            'acceptedPrivacy': true,
            'emailMarketingOptIn': false,
          },
        );
        if (result is! Map<String, dynamic>) {
          throw const ApiFailure(
            'The registration endpoint returned an invalid response.',
          );
        }
        response = result;
      } else {
        final result = await hospitalityApi.postJson(
          'storefront/auth/login',
          principal: ApiPrincipal.customer,
          tenant: widget.tenant,
          authenticated: false,
          body: {'email': _email.text.trim(), 'password': _password.text},
        );
        if (result is! Map<String, dynamic>) {
          throw const ApiFailure(
            'The sign-in endpoint returned an invalid response.',
          );
        }
        response = result;
      }
      await hospitalityApi.saveTokens(
        ApiPrincipal.customer,
        widget.tenant,
        response,
      );
      await hospitalityApi.saveTenant(ApiPrincipal.customer, widget.tenant);
      if (!mounted) return;
      Navigator.of(context).pop(
        MobileSession(
          principal: ApiPrincipal.customer,
          tenant: widget.tenant,
          email: _email.text.trim(),
        ),
      );
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not connect to the API: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        _teamCode
            ? 'Team member sign in'
            : _register
            ? 'Create your account'
            : 'Customer sign in',
      ),
      actions: [
        PopupMenuButton<String>(
          tooltip: 'Choose sign-in method',
          onSelected: (value) => setState(() {
            _teamCode = value == 'team';
            _register = value == 'register';
            _error = null;
            _codeSent = false;
          }),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'individual', child: Text('Password sign in')),
            PopupMenuItem(value: 'team', child: Text('Team email code')),
            PopupMenuItem(value: 'register', child: Text('Create an account')),
          ],
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: MobileLayout.dialogMaxWidth,
        ),
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(MobileSpacing.lgPlus),
            children: [
              Text(
                _teamCode
                    ? 'Use your team account'
                    : _register
                    ? 'Join this storefront'
                    : 'Welcome back',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: MobileSpacing.xxsPlus),
              Text(
                'Signing in to ${widget.tenant}.',
                style: const TextStyle(color: MobilePalette.mutedText),
              ),
              const SizedBox(height: MobileSpacing.lgPlus),
              if (_register) ...[
                _LabeledField(
                  label: 'Full name',
                  controller: _name,
                  textInputAction: TextInputAction.next,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter your name.'
                      : null,
                ),
                const SizedBox(height: MobileSpacing.smPlus),
                _LabeledField(
                  label: 'Phone',
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a phone number.'
                      : null,
                ),
                const SizedBox(height: MobileSpacing.smPlus),
              ],
              _LabeledField(
                label: 'Email',
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                validator: (value) => value == null || !value.contains('@')
                    ? 'Enter a valid email address.'
                    : null,
              ),
              if (!_teamCode) ...[
                const SizedBox(height: MobileSpacing.smPlus),
                _LabeledField(
                  label: 'Password',
                  controller: _password,
                  obscureText: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  validator: (value) => value == null || value.isEmpty
                      ? 'Enter your password.'
                      : _register && value.length < 8
                      ? 'Use at least 8 characters.'
                      : null,
                ),
              ],
              if (_teamCode && _codeSent) ...[
                const SizedBox(height: MobileSpacing.smPlus),
                _LabeledField(
                  label: '6-digit code',
                  controller: _code,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  validator: (value) =>
                      value == null ||
                          !RegExp(r'^\d{6}$').hasMatch(value.trim())
                      ? 'Enter the 6-digit code sent to your email.'
                      : null,
                ),
              ],
              if (_register) ...[
                const SizedBox(height: MobileSpacing.xxs),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _acceptedPolicies,
                  onChanged: (value) =>
                      setState(() => _acceptedPolicies = value ?? false),
                  title: const Text(
                    'I accept the Terms and Privacy Policy',
                    style: TextStyle(fontSize: MobileTypography.body),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: MobileSpacing.buttonVertical),
                _InlineError(_error!),
              ],
              const SizedBox(height: MobileSpacing.fieldInset),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: MobileSpacing.sm,
                  ),
                  child: _busy
                      ? const SizedBox(
                          height: MobileSpacing.lg,
                          width: MobileSpacing.lg,
                          child: CircularProgressIndicator(
                            strokeWidth: MobileLayout.progressStrokeWidth,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          _teamCode
                              ? _codeSent
                                    ? 'Verify code'
                                    : 'Send sign-in code'
                              : _register
                              ? 'Create account'
                              : 'Sign in',
                        ),
                ),
              ),
              if (_teamCode && _codeSent)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() => _codeSent = false),
                  child: const Text('Send another code'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class CustomerCheckoutScreen extends StatefulWidget {
  const CustomerCheckoutScreen({
    super.key,
    required this.tenant,
    required this.session,
    required this.venueId,
    required this.items,
    required this.quantities,
  });

  final String tenant;
  final MobileSession? session;
  final String venueId;
  final List<Map<String, dynamic>> items;
  final Map<String, int> quantities;

  @override
  State<CustomerCheckoutScreen> createState() => _CustomerCheckoutScreenState();
}

class _CustomerCheckoutScreenState extends State<CustomerCheckoutScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _street = TextEditingController();
  final _partnerCode = TextEditingController();
  final _account = TextEditingController();
  final _expiryMonth = TextEditingController();
  final _expiryYear = TextEditingController();
  final _cvv = TextEditingController();
  bool _delivery = false;
  bool _placing = false;
  String? _error;
  String? _pendingPaymentOrderId;
  String? _paymentMethod;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _street.dispose();
    _partnerCode.dispose();
    _account.dispose();
    _expiryMonth.dispose();
    _expiryYear.dispose();
    _cvv.dispose();
    super.dispose();
  }

  Future<MobileSession?> _ensureSession() async {
    if (widget.session != null) return widget.session;
    return Navigator.of(context).push<MobileSession>(
      MaterialPageRoute(
        builder: (_) => CustomerSignInScreen(tenant: widget.tenant),
      ),
    );
  }

  Future<void> _placeOrder() async {
    if (_placing) return;
    if (_name.text.trim().isEmpty || _phone.text.trim().isEmpty) {
      setState(() => _error = 'Enter your name and phone number.');
      return;
    }
    if (_delivery && _street.text.trim().isEmpty) {
      setState(() => _error = 'Enter the delivery street address.');
      return;
    }
    final paymentMethod = _paymentMethod;
    if (paymentMethod == null) {
      setState(() => _error = 'Choose a payment method.');
      return;
    }
    final accountNumber = _account.text.trim();
    final cardNumber = accountNumber.replaceAll(RegExp(r'[\s-]'), '');
    if (paymentMethod != 'cash' &&
        (_partnerCode.text.trim().isEmpty || accountNumber.isEmpty)) {
      setState(() => _error = 'Enter the payment partner and account number.');
      return;
    }
    final expiryMonth = int.tryParse(_expiryMonth.text.trim());
    final expiryYear = int.tryParse(_expiryYear.text.trim());
    final cvv = _cvv.text.trim();
    if (paymentMethod == 'card' &&
        (expiryMonth == null ||
            expiryMonth < 1 ||
            expiryMonth > 12 ||
            expiryYear == null ||
            expiryYear < 1 ||
            expiryYear > 99 ||
            !RegExp(r'^\d{12,19}$').hasMatch(cardNumber) ||
            !RegExp(r'^\d{3,4}$').hasMatch(cvv))) {
      setState(
        () => _error =
            'Enter a valid card number, expiry month/year (YY), and 3- or 4-digit CVV.',
      );
      return;
    }
    setState(() {
      _placing = true;
      _error = null;
    });
    try {
      final session = await _ensureSession();
      if (session == null || !mounted) return;
      final lines = widget.quantities.entries
          .where((entry) => entry.value > 0)
          .map(
            (entry) => {
              'menuItemId': entry.key,
              'quantity': entry.value,
              'notes': null,
            },
          )
          .toList();
      final body = <String, dynamic>{
        'venueId': widget.venueId,
        'fulfillmentType': _delivery ? 'Delivery' : 'Pickup',
        'lines': lines,
        'deliveryAddress': _delivery
            ? {
                'street': _street.text.trim(),
                'city': null,
                'region': null,
                'postalCode': null,
                'country': null,
                'notes': null,
                'latitude': null,
                'longitude': null,
              }
            : null,
        'customerName': _name.text.trim(),
        'customerPhone': _phone.text.trim(),
        'paymentMethod': paymentMethod,
      };
      var orderId = _pendingPaymentOrderId;
      if (orderId == null) {
        final placed = await hospitalityApi.postJson(
          'storefront/orders',
          principal: ApiPrincipal.customer,
          tenant: session.tenant,
          body: body,
        );
        orderId = placed is Map
            ? _stringValue(Map<String, dynamic>.from(placed), ['orderId'])
            : null;
        if (orderId == null) {
          throw const ApiFailure(
            'The order response did not include an order ID.',
          );
        }
        if (paymentMethod != 'cash') {
          _pendingPaymentOrderId = orderId;
        }
      }
      if (paymentMethod != 'cash') {
        final payment = await hospitalityApi.postJson(
          'storefront/orders/$orderId/payment',
          principal: ApiPrincipal.customer,
          tenant: session.tenant,
          body: {
            'partnerCode': _partnerCode.text.trim(),
            'accountNoOrCardNoOrMSISDN': paymentMethod == 'card'
                ? cardNumber
                : accountNumber,
            'accountName': _name.text.trim(),
            'expiryDateMonth': expiryMonth ?? 0,
            'expiryDateYear': expiryYear ?? 0,
            'cvv': cvv,
            'narration': 'Mobile app order payment',
          },
        );
        if (payment is Map) {
          final redirect = _stringValue(Map<String, dynamic>.from(payment), [
            'redirectHtml',
            'clientSecret',
          ]);
          if (redirect != null && redirect.startsWith('http')) {
            await launchUrl(
              Uri.parse(redirect),
              mode: LaunchMode.externalApplication,
            );
          }
        }
      }
      if (!mounted) return;
      _pendingPaymentOrderId = null;
      _showMessage(
        context,
        paymentMethod == 'cash'
            ? 'Order placed. Pay cash when it arrives.'
            : 'Order placed and payment initiated.',
      );
      Navigator.of(context).pop(true);
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(
          () => _error = _pendingPaymentOrderId == null
              ? error.message
              : 'Order placed, but payment failed: ${error.message}. Retry payment to avoid placing a duplicate order.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = _pendingPaymentOrderId == null
              ? 'Could not place order: $error'
              : 'Order placed, but payment failed: $error. Retry payment to avoid placing a duplicate order.',
        );
      }
    } finally {
      if (mounted) setState(() => _placing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtotal = widget.items.fold<double>(0, (total, item) {
      final id = _stringValue(item, ['id']);
      final price = item['price'];
      if (id == null || price is! num) return total;
      return total + price.toDouble() * (widget.quantities[id] ?? 0);
    });
    return Scaffold(
      appBar: AppBar(title: const Text('Review order')),
      body: ListView(
        padding: const EdgeInsets.all(MobileSpacing.sectionTop),
        children: [
          for (final item in widget.items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_stringValue(item, ['name']) ?? 'Item'),
              subtitle: Text(
                'Quantity ${widget.quantities[_stringValue(item, ['id'])] ?? 0}',
              ),
              trailing: Text(
                _formatPrice(
                  item['price'],
                  _stringValue(item, ['currencyCode']) ?? '',
                  widget.quantities[_stringValue(item, ['id'])] ?? 0,
                ),
              ),
            ),
          const Divider(height: MobileSpacing.xlCompact),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Subtotal',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                subtotal.toStringAsFixed(2),
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: MobileSpacing.lg),
          _LabeledField(
            label: 'Name for the order',
            controller: _name,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: MobileSpacing.sm),
          _LabeledField(
            label: 'Phone number',
            controller: _phone,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: MobileSpacing.buttonVertical),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Deliver this order'),
            subtitle: const Text('Leave off for venue pickup'),
            value: _delivery,
            onChanged: (value) => setState(() => _delivery = value),
          ),
          if (_delivery) ...[
            const SizedBox(height: MobileSpacing.xs),
            _LabeledField(
              label: 'Delivery street address',
              controller: _street,
              textInputAction: TextInputAction.done,
            ),
          ],
          const SizedBox(height: MobileSpacing.xs),
          const Text(
            'Payment',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          AbsorbPointer(
            absorbing: _pendingPaymentOrderId != null,
            child: RadioGroup<String>(
              groupValue: _paymentMethod,
              onChanged: (value) => setState(() => _paymentMethod = value),
              child: const Column(
                children: [
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: 'cash',
                    title: Text('Cash'),
                    subtitle: Text('Pay on pickup or delivery'),
                  ),
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: 'card',
                    title: Text('Card'),
                  ),
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: 'mobileMoney',
                    title: Text('Mobile money'),
                  ),
                ],
              ),
            ),
          ),
          if (_paymentMethod != null && _paymentMethod != 'cash') ...[
            _LabeledField(
              label: 'Payment partner code',
              controller: _partnerCode,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: MobileSpacing.sm),
            _LabeledField(
              label: _paymentMethod == 'card'
                  ? 'Card number'
                  : 'Mobile money number',
              controller: _account,
              keyboardType: _paymentMethod == 'card'
                  ? TextInputType.number
                  : TextInputType.phone,
              textInputAction: TextInputAction.next,
            ),
            if (_paymentMethod == 'card') ...[
              const SizedBox(height: MobileSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: _LabeledField(
                      label: 'Expiry month',
                      controller: _expiryMonth,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: MobileSpacing.buttonVertical),
                  Expanded(
                    child: _LabeledField(
                      label: 'Expiry year (YY)',
                      controller: _expiryYear,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: MobileSpacing.buttonVertical),
                  Expanded(
                    child: _LabeledField(
                      label: 'CVV',
                      controller: _cvv,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                    ),
                  ),
                ],
              ),
            ],
          ],
          if (_pendingPaymentOrderId != null) ...[
            const SizedBox(height: MobileSpacing.sm),
            const Text(
              'Your order is placed. Retry payment here to avoid creating a duplicate order.',
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: MobileSpacing.fieldInset),
            _InlineError(_error!),
          ],
          const SizedBox(height: MobileSpacing.sectionTop),
          FilledButton(
            onPressed: _placing ? null : _placeOrder,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: MobileSpacing.sm),
              child: _placing
                  ? const SizedBox(
                      height: MobileSpacing.lg,
                      width: MobileSpacing.lg,
                      child: CircularProgressIndicator(
                        strokeWidth: MobileLayout.progressStrokeWidth,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      _pendingPaymentOrderId == null
                          ? 'Place order'
                          : 'Retry payment',
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatPrice(dynamic price, String currency, int quantity) {
  if (price is! num) return currency;
  return '$currency ${(price * quantity).toStringAsFixed(2)}';
}

class CustomerHotelToursTab extends StatefulWidget {
  const CustomerHotelToursTab({
    super.key,
    required this.tenant,
    required this.session,
    required this.onSignIn,
  });

  final String? tenant;
  final MobileSession? session;
  final Future<void> Function() onSignIn;

  @override
  State<CustomerHotelToursTab> createState() => _CustomerHotelToursTabState();
}

class _CustomerHotelToursTabState extends State<CustomerHotelToursTab>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<Map<String, dynamic>> _hotelBookings = [];
  List<Map<String, dynamic>> _tourCatalog = [];
  List<Map<String, dynamic>> _tourBookings = [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void didUpdateWidget(covariant CustomerHotelToursTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tenant != widget.tenant ||
        oldWidget.session?.email != widget.session?.email) {
      _load();
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final tenant = widget.tenant;
    if (tenant == null || tenant.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tourCatalog = await hospitalityApi.getRows(
        'storefront/tours',
        principal: ApiPrincipal.customer,
        tenant: tenant,
      );
      final hotelBookings = widget.session == null
          ? <Map<String, dynamic>>[]
          : await hospitalityApi.getRows(
              'storefront/hotel-reservations',
              principal: ApiPrincipal.customer,
              tenant: tenant,
            );
      final tourBookings = widget.session == null
          ? <Map<String, dynamic>>[]
          : await hospitalityApi.getRows(
              'storefront/tours/bookings',
              principal: ApiPrincipal.customer,
              tenant: tenant,
            );
      if (!mounted) return;
      setState(() {
        _hotelBookings = hotelBookings;
        _tourCatalog = tourCatalog;
        _tourBookings = tourBookings;
        _loading = false;
      });
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not load stays and tours: $error';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tenant == null || widget.tenant!.isEmpty) {
      return const _CustomerNeedsTenant(
        title: 'Choose a restaurant first',
        detail: 'Select a storefront to browse hotel stays and tours.',
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Stay & tours'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Catalog'),
            Tab(text: 'My hotel'),
            Tab(text: 'My tours'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      MobileSpacing.sectionTop,
                      MobileSpacing.sm,
                      MobileSpacing.sectionTop,
                      0,
                    ),
                    child: _InlineError(_error!),
                  ),
                if (widget.session == null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      MobileSpacing.sectionTop,
                      MobileSpacing.sm,
                      MobileSpacing.sectionTop,
                      0,
                    ),
                    child: OutlinedButton.icon(
                      onPressed: widget.onSignIn,
                      icon: const Icon(Icons.login),
                      label: const Text('Sign in to manage bookings'),
                    ),
                  ),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [
                      _CustomerRecordList(
                        records: _tourCatalog,
                        emptyTitle: 'No tours available',
                        emptyDetail:
                            'Published tour packages will appear here.',
                      ),
                      _CustomerRecordList(
                        records: _hotelBookings,
                        emptyTitle: 'No hotel stays',
                        emptyDetail: 'Sign in to view your hotel reservations.',
                      ),
                      _CustomerRecordList(
                        records: _tourBookings,
                        emptyTitle: 'No tour bookings',
                        emptyDetail:
                            'Sign in to view and manage tour bookings.',
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class CustomerOrdersTab extends StatelessWidget {
  const CustomerOrdersTab({
    super.key,
    required this.tenant,
    required this.session,
    required this.onSignIn,
  });

  final String? tenant;
  final MobileSession? session;
  final Future<void> Function() onSignIn;

  @override
  Widget build(BuildContext context) {
    if (tenant == null || tenant!.isEmpty) {
      return const _CustomerNeedsTenant(
        title: 'Choose a restaurant first',
        detail: 'Find a storefront in Explore to see its customer features.',
      );
    }
    if (session == null) {
      return _CustomerSignInPrompt(
        title: 'Your orders',
        detail: 'Sign in to view order and delivery status.',
        onSignIn: onSignIn,
      );
    }
    return _CustomerRowsTab(
      title: 'Your orders',
      path: 'storefront/orders?page=1&pageSize=30',
      session: session!,
      emptyMessage: 'Orders you place with this venue will appear here.',
    );
  }
}

class CustomerReservationsTab extends StatefulWidget {
  const CustomerReservationsTab({
    super.key,
    required this.tenant,
    required this.session,
    required this.onTenantSaved,
    required this.onSignIn,
  });

  final String? tenant;
  final MobileSession? session;
  final ValueChanged<String> onTenantSaved;
  final Future<void> Function() onSignIn;

  @override
  State<CustomerReservationsTab> createState() =>
      _CustomerReservationsTabState();
}

class _CustomerReservationsTabState extends State<CustomerReservationsTab> {
  List<Map<String, dynamic>> _reservations = [];
  List<Map<String, dynamic>> _venues = [];
  String? _venueId;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.tenant != null && widget.session != null) _load();
  }

  @override
  void didUpdateWidget(covariant CustomerReservationsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tenant != oldWidget.tenant ||
        widget.session?.email != oldWidget.session?.email) {
      if (widget.tenant != null && widget.session != null) {
        _load();
      }
    }
  }

  Future<void> _load() async {
    final tenant = widget.tenant;
    final session = widget.session;
    if (tenant == null || session == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        hospitalityApi.getRows(
          'storefront/reservations',
          principal: ApiPrincipal.customer,
          tenant: tenant,
        ),
        hospitalityApi.getRows(
          'storefront/venues',
          principal: ApiPrincipal.customer,
          tenant: tenant,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _reservations = results[0];
        _venues = results[1];
        _venueId ??= _venues.length == 1
            ? _stringValue(_venues.single, ['id', 'venueId'])
            : null;
        _loading = false;
      });
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.message;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not load reservations: $error';
        });
      }
    }
  }

  Future<void> _cancelReservation(Map<String, dynamic> reservation) async {
    final id = _stringValue(reservation, ['id', 'reservationId']);
    if (id == null || widget.tenant == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel reservation'),
        content: const Text('Cancel this table reservation request?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await hospitalityApi.postJson(
        'storefront/reservations/$id/cancel',
        principal: ApiPrincipal.customer,
        tenant: widget.tenant!,
        body: const {},
      );
      if (!mounted) return;
      _showMessage(context, 'Reservation cancelled.');
      await _load();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _createReservation() async {
    if (_venueId == null || widget.session == null) return;
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      initialDate: now.add(const Duration(days: 1)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );
    if (time == null || !mounted) return;
    final partyController = TextEditingController();
    final notesController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Request a table'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: partyController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Party size'),
            ),
            const SizedBox(height: MobileSpacing.buttonVertical),
            TextField(
              controller: notesController,
              decoration: const InputDecoration(labelText: 'Notes (optional)'),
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
    final partySize = int.tryParse(partyController.text.trim());
    final notes = notesController.text.trim();
    partyController.dispose();
    notesController.dispose();
    if (confirmed != true ||
        partySize == null ||
        partySize < 1 ||
        partySize > 20) {
      if (confirmed == true && mounted) {
        _showMessage(context, 'Party size must be from 1 to 20.');
      }
      return;
    }
    final dateTime = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    try {
      final availableTables = await hospitalityApi.getRows(
        'storefront/reservations/availability/tables',
        principal: ApiPrincipal.customer,
        tenant: widget.tenant!,
        query: {
          'venueId': _venueId!,
          'partySize': partySize.toString(),
          'reservationTime': dateTime.toUtc().toIso8601String(),
        },
      );
      if (availableTables.isEmpty) {
        throw const ApiFailure(
          'No tables are available for that time and party size.',
        );
      }
      await hospitalityApi.postJson(
        'storefront/reservations',
        principal: ApiPrincipal.customer,
        tenant: widget.tenant!,
        body: {
          'venueId': _venueId,
          'partySize': partySize,
          'reservationTime': dateTime.toUtc().toIso8601String(),
          'notes': notes.isEmpty ? null : notes,
          'diningTableId': _stringValue(availableTables.first, [
            'id',
            'diningTableId',
          ]),
        },
      );
      if (!mounted) return;
      _showMessage(context, 'Reservation request sent.');
      await _load();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not request a table: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tenant == null || widget.tenant!.isEmpty) {
      return const _CustomerNeedsTenant(
        title: 'Choose a restaurant first',
        detail: 'Find a storefront in Explore before requesting a table.',
      );
    }
    if (widget.session == null) {
      return _CustomerSignInPrompt(
        title: 'Reservations',
        detail: 'Sign in to manage your bookings.',
        onSignIn: widget.onSignIn,
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            MobileSpacing.sectionTop,
            MobileSpacing.sectionTop,
            MobileSpacing.sectionTop,
            MobileSpacing.buttonVertical,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Reservations',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: enamel,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: _venues.isEmpty ? null : _createReservation,
                icon: const Icon(Icons.add),
                label: const Text('Request'),
              ),
            ],
          ),
        ),
        if (_venues.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MobileSpacing.sectionTop,
              0,
              MobileSpacing.sectionTop,
              MobileSpacing.sm,
            ),
            child: DropdownButtonFormField<String>(
              initialValue: _venueId,
              decoration: const InputDecoration(labelText: 'Venue'),
              items: _venues
                  .map((venue) {
                    final id = _stringValue(venue, ['id', 'venueId']);
                    return DropdownMenuItem<String>(
                      value: id,
                      child: Text(_stringValue(venue, ['name']) ?? 'Venue'),
                    );
                  })
                  .where((item) => item.value != null)
                  .toList(),
              onChanged: (value) => setState(() => _venueId = value),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MobileSpacing.sectionTop,
            ),
            child: _InlineError(_error!),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _reservations.isEmpty
              ? const _ScrollableMessage(
                  child: _EmptyState(
                    icon: Icons.event_available_outlined,
                    title: 'No reservations yet',
                    detail:
                        'Your table requests and bookings will appear here.',
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(MobileSpacing.sectionTop),
                  itemCount: _reservations.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: MobileSpacing.xsPlus),
                  itemBuilder: (context, index) => Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _cancelReservation(_reservations[index]),
                      child: Padding(
                        padding: const EdgeInsets.only(
                          bottom: MobileSpacing.xs,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _RecordCard(
                              record: _reservations[index],
                              index: index,
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: MobileSpacing.fieldInset,
                              ),
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Text(
                                  'Cancel reservation',
                                  style: TextStyle(
                                    color: indigo,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class CustomerAccountTab extends StatefulWidget {
  const CustomerAccountTab({
    super.key,
    required this.tenant,
    required this.session,
    required this.restoring,
    required this.restoreError,
    required this.onSignIn,
    required this.onSignOut,
  });

  final String? tenant;
  final MobileSession? session;
  final bool restoring;
  final String? restoreError;
  final Future<void> Function() onSignIn;
  final Future<void> Function() onSignOut;

  @override
  State<CustomerAccountTab> createState() => _CustomerAccountTabState();
}

class _CustomerAccountTabState extends State<CustomerAccountTab> {
  Map<String, dynamic>? _preferences;
  bool _loadingPreferences = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  @override
  void didUpdateWidget(covariant CustomerAccountTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.session?.email != oldWidget.session?.email) _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    if (widget.session == null) return;
    setState(() {
      _loadingPreferences = true;
      _error = null;
    });
    try {
      final result = await hospitalityApi.getJson(
        'storefront/auth/me/communication-preferences',
        principal: ApiPrincipal.customer,
        tenant: widget.session!.tenant,
      );
      if (mounted) {
        setState(() {
          _preferences = result is Map<String, dynamic> ? result : null;
          _loadingPreferences = false;
        });
      }
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loadingPreferences = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not load preferences: $error';
          _loadingPreferences = false;
        });
      }
    }
  }

  Future<void> _setPreference(String field, bool value) async {
    final session = widget.session;
    if (session == null) return;
    final current = Map<String, dynamic>.from(_preferences ?? {});
    current[field] = value;
    setState(() => _preferences = current);
    try {
      await hospitalityApi.putJson(
        'storefront/auth/me/communication-preferences',
        principal: ApiPrincipal.customer,
        tenant: session.tenant,
        body: {
          'emailMarketingOptIn': current['emailMarketingOptIn'] == true,
          'smsMarketingOptIn': current['smsMarketingOptIn'] == true,
        },
      );
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
        await _loadPreferences();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.restoring) {
      return const Center(child: CircularProgressIndicator());
    }
    final session = widget.session;
    if (session == null) {
      return _ScrollableMessage(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.restoreError != null) ...[
              _InlineError(widget.restoreError!),
              const SizedBox(height: MobileSpacing.fieldInset),
            ],
            const Icon(
              Icons.person_outline,
              color: indigo,
              size: MobileIconSize.emptyState,
            ),
            const SizedBox(height: MobileSpacing.buttonVertical),
            const Text(
              'Your account',
              style: TextStyle(
                fontSize: MobileTypography.titleLarge,
                color: enamel,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: MobileSpacing.dense),
            Text(
              widget.tenant == null
                  ? 'Find a restaurant in Explore, then sign in to access your account.'
                  : 'Sign in to manage your customer account.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: MobilePalette.mutedText,
                height: MobileTypography.relaxedLineHeight,
              ),
            ),
            if (widget.tenant != null) ...[
              const SizedBox(height: MobileSpacing.md),
              FilledButton(
                onPressed: widget.onSignIn,
                child: const Text('Sign in'),
              ),
            ],
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        MobileSpacing.sectionTop,
        MobileSpacing.sectionTop,
        MobileSpacing.sectionTop,
        MobileSpacing.xl,
      ),
      children: [
        Text(
          'Your account',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: enamel,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: MobileSpacing.smPlus),
        Card(
          child: ListTile(
            leading: const CircleAvatar(
              backgroundColor: MobilePalette.infoSurface,
              child: Icon(Icons.person_outline, color: indigo),
            ),
            title: Text(session.email),
            subtitle: Text('Customer · ${session.tenant}'),
          ),
        ),
        const SizedBox(height: MobileSpacing.sectionTop),
        const _SectionLabel('COMMUNICATION PREFERENCES'),
        const SizedBox(height: MobileSpacing.xs),
        if (_loadingPreferences)
          const Center(child: CircularProgressIndicator())
        else if (_preferences != null) ...[
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: MobileSpacing.sm,
            ),
            tileColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MobileRadius.compactPlus),
              side: const BorderSide(color: line),
            ),
            title: const Text('Email updates'),
            subtitle: const Text('Offers and news from this venue'),
            value: _preferences!['emailMarketingOptIn'] == true,
            onChanged: (value) => _setPreference('emailMarketingOptIn', value),
          ),
          const SizedBox(height: MobileSpacing.xs),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: MobileSpacing.sm,
            ),
            tileColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MobileRadius.compactPlus),
              side: const BorderSide(color: line),
            ),
            title: const Text('SMS updates'),
            subtitle: const Text('Messages from this venue'),
            value: _preferences!['smsMarketingOptIn'] == true,
            onChanged: (value) => _setPreference('smsMarketingOptIn', value),
          ),
        ] else
          _ErrorPanel(
            title: 'Preferences unavailable',
            detail: _error ?? 'The API did not return communication settings.',
            onRetry: _loadPreferences,
          ),
        if (_error != null) ...[
          const SizedBox(height: MobileSpacing.buttonVertical),
          _InlineError(_error!),
        ],
        const SizedBox(height: MobileSpacing.lg),
        OutlinedButton.icon(
          onPressed: widget.onSignOut,
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
        ),
      ],
    );
  }
}

class _CustomerRecordList extends StatelessWidget {
  const _CustomerRecordList({
    required this.records,
    required this.emptyTitle,
    required this.emptyDetail,
  });

  final List<Map<String, dynamic>> records;
  final String emptyTitle;
  final String emptyDetail;

  @override
  Widget build(BuildContext context) => records.isEmpty
      ? _ScrollableMessage(
          child: _EmptyState(
            icon: Icons.travel_explore_outlined,
            title: emptyTitle,
            detail: emptyDetail,
          ),
        )
      : ListView.separated(
          padding: const EdgeInsets.all(MobileSpacing.sectionTop),
          itemCount: records.length,
          separatorBuilder: (_, _) =>
              const SizedBox(height: MobileSpacing.buttonVertical),
          itemBuilder: (context, index) {
            final record = records[index];
            final title =
                _stringValue(record, [
                  'name',
                  'packageName',
                  'roomTypeName',
                  'bookingReference',
                ]) ??
                'Booking';
            final status = _stringValue(record, [
              'status',
              'bookingStatus',
              'state',
            ]);
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(MobileSpacing.fieldInset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              color: enamel,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (status != null) _StatusChip(status),
                      ],
                    ),
                    if (record['checkIn'] != null ||
                        record['checkOut'] != null ||
                        record['departureDate'] != null)
                      Padding(
                        padding: const EdgeInsets.only(
                          top: MobileSpacing.xxsPlus,
                        ),
                        child: Text(
                          [
                            record['checkIn'],
                            record['checkOut'],
                            record['departureDate'],
                          ].where((value) => value != null).join(' → '),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
}

class _CustomerRowsTab extends StatelessWidget {
  const _CustomerRowsTab({
    required this.title,
    required this.path,
    required this.session,
    required this.emptyMessage,
  });

  final String title;
  final String path;
  final MobileSession session;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) => ApiRecordsScreen(
    title: title,
    path: path,
    session: session,
    emptyMessage: emptyMessage,
  );
}

class _CustomerSignInPrompt extends StatelessWidget {
  const _CustomerSignInPrompt({
    required this.title,
    required this.detail,
    required this.onSignIn,
  });

  final String title;
  final String detail;
  final Future<void> Function()? onSignIn;

  @override
  Widget build(BuildContext context) => _ScrollableMessage(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.person_outline,
          color: indigo,
          size: MobileIconSize.emptyState,
        ),
        const SizedBox(height: MobileSpacing.buttonVertical),
        Text(
          title,
          style: const TextStyle(
            fontSize: MobileTypography.titleLarge,
            color: enamel,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: MobileSpacing.dense),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: MobilePalette.mutedText,
            height: MobileTypography.relaxedLineHeight,
          ),
        ),
        if (onSignIn != null) ...[
          const SizedBox(height: MobileSpacing.md),
          FilledButton(onPressed: onSignIn, child: const Text('Sign in')),
        ],
      ],
    ),
  );
}

class _CustomerNeedsTenant extends StatelessWidget {
  const _CustomerNeedsTenant({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => _ScrollableMessage(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.storefront_outlined,
          color: indigo,
          size: MobileIconSize.emptyState,
        ),
        const SizedBox(height: MobileSpacing.buttonVertical),
        Text(
          title,
          style: const TextStyle(
            fontSize: MobileTypography.titleLarge,
            color: enamel,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: MobileSpacing.dense),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: MobilePalette.mutedText,
            height: MobileTypography.relaxedLineHeight,
          ),
        ),
      ],
    ),
  );
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({
    required this.label,
    required this.controller,
    this.hint,
    this.validator,
    this.keyboardType,
    this.textInputAction,
    this.obscureText = false,
    this.prefixIcon,
    this.suffix,
    this.onSubmitted,
  });

  final String label;
  final String? hint;
  final TextEditingController controller;
  final String? Function(String?)? validator;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final IconData? prefixIcon;
  final Widget? suffix;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    validator: validator,
    keyboardType: keyboardType,
    textInputAction: textInputAction,
    obscureText: obscureText,
    onFieldSubmitted: onSubmitted,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: prefixIcon == null ? null : Icon(prefixIcon),
      suffixIcon: suffix,
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: const TextStyle(
      color: MobilePalette.alternateNeutralText,
      fontSize: MobileTypography.caption,
      fontWeight: FontWeight.w800,
      letterSpacing: MobileTypography.sectionLabelLetterSpacing,
    ),
  );
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(MobileRadius.compactLarge),
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.sm),
        child: Row(
          children: [
            Container(
              width: MobileLayout.compactIconContainerSize,
              height: MobileLayout.compactIconContainerSize,
              decoration: BoxDecoration(
                color: MobilePalette.successTileSurface,
                borderRadius: BorderRadius.circular(MobileRadius.compactPlus),
              ),
              child: Icon(
                icon,
                color: MobilePalette.successText,
                size: MobileIconSize.smallPlus,
              ),
            ),
            const SizedBox(width: MobileSpacing.inline),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: MobileSpacing.micro),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: MobilePalette.mutedText,
                      fontSize: MobileTypography.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: MobilePalette.mutedText),
          ],
        ),
      ),
    ),
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip(this.status);

  final String status;

  @override
  Widget build(BuildContext context) {
    final normalized = status.toLowerCase();
    final Color color;
    final Color background;
    if (normalized.contains('cancel') ||
        normalized.contains('failed') ||
        normalized.contains('overdue')) {
      color = MobilePalette.deepErrorText;
      background = MobilePalette.errorSurfaceTint;
    } else if (normalized.contains('pending') ||
        normalized.contains('review') ||
        normalized.contains('delay')) {
      color = MobilePalette.warningTextNotice;
      background = MobilePalette.warningNoticeSurface;
    } else {
      color = MobilePalette.successText;
      background = MobilePalette.successSurfaceTint;
    }
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MobileSpacing.xs,
        vertical: MobileSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(MobileRadius.micro),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: color,
          fontSize: MobileTypography.micro,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(MobileSpacing.sm),
    decoration: BoxDecoration(
      color: MobilePalette.errorSurfaceTint,
      border: Border.all(color: MobilePalette.errorBorderStrong),
      borderRadius: BorderRadius.circular(MobileRadius.tooltip),
    ),
    child: Text(
      message,
      style: const TextStyle(
        color: MobilePalette.deepErrorText,
        fontSize: MobileTypography.body,
        height: MobileTypography.bodyLineHeight,
      ),
    ),
  );
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.title, required this.detail, this.onRetry});

  final String title;
  final String detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: MobilePalette.deepErrorText,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: MobileSpacing.dense),
          Text(
            detail,
            style: const TextStyle(
              color: MobilePalette.alternateNeutralText,
              fontSize: MobileTypography.bodySmall,
              height: MobileTypography.readableLineHeight,
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: MobileSpacing.xs),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ],
      ),
    ),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: MobileIconSize.extraLarge, color: indigo),
      const SizedBox(height: MobileSpacing.buttonVertical),
      Text(
        title,
        style: const TextStyle(
          color: enamel,
          fontWeight: FontWeight.w700,
          fontSize: MobileTypography.title,
        ),
      ),
      const SizedBox(height: MobileSpacing.xxs),
      Text(
        detail,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: MobilePalette.mutedText,
          fontSize: MobileTypography.body,
          height: MobileTypography.readableLineHeight,
        ),
      ),
    ],
  );
}

class _ScrollableMessage extends StatelessWidget {
  const _ScrollableMessage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(MobileSpacing.xl),
            child: child,
          ),
        ),
      ),
    ),
  );
}

String _welcomeName(String email) {
  final local = email.split('@').first.trim();
  if (local.isEmpty) return 'Good morning';
  final name = local
      .replaceAll(RegExp(r'[._-]+'), ' ')
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .map(
        (part) =>
            '${part.substring(0, 1).toUpperCase()}${part.substring(1).toLowerCase()}',
      )
      .join(' ');
  return 'Good morning, $name';
}

String _todayLabel() {
  final now = DateTime.now();
  const days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${days[now.weekday - 1]}, ${now.day} ${months[now.month - 1]}';
}

String? _stringValue(dynamic row, List<String> keys) {
  if (row is! Map) return null;
  for (final key in keys) {
    final value = row[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }
  }
  return null;
}

String _label(String key) {
  final spaced = key.replaceAllMapped(
    RegExp(r'([a-z0-9])([A-Z])'),
    (match) => '${match[1]} ${match[2]}',
  );
  return spaced[0].toUpperCase() + spaced.substring(1);
}

String _displayValue(dynamic value) {
  if (value is DateTime) return value.toLocal().toString();
  if (value is String && DateTime.tryParse(value) != null) {
    return DateTime.parse(value).toLocal().toString();
  }
  if (value is bool) return value ? 'Yes' : 'No';
  return value.toString();
}

void _showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
