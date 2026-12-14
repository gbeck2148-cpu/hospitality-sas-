import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class TenantPasswordRecoveryScreen extends StatefulWidget {
  const TenantPasswordRecoveryScreen({
    super.key,
    required this.tenant,
    this.initialEmail = '',
    this.api,
  });

  final String tenant;
  final String initialEmail;
  final HospitalityApi? api;

  @override
  State<TenantPasswordRecoveryScreen> createState() =>
      _TenantPasswordRecoveryScreenState();
}

class _TenantPasswordRecoveryScreenState
    extends State<TenantPasswordRecoveryScreen> {
  final _requestFormKey = GlobalKey<FormState>();
  final _resetFormKey = GlobalKey<FormState>();
  late final TextEditingController _tenantController;
  late final TextEditingController _emailController;
  final _tokenController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _notice;
  bool _passwordReset = false;
  late final HospitalityApi _api;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? hospitalityApi;
    _tenantController = TextEditingController(text: widget.tenant);
    _emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _tenantController.dispose();
    _emailController.dispose();
    _tokenController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _requestReset() async {
    final tenant = _tenantController.text.trim();
    if (tenant.isEmpty) {
      setState(() => _error = 'Enter your tenant subdomain.');
      return;
    }
    if (!_requestFormKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await _api.postJson(
        'auth/forgot-password',
        principal: ApiPrincipal.tenant,
        tenant: tenant,
        authenticated: false,
        body: {'email': _emailController.text.trim(), 'subdomain': tenant},
      );
      if (!mounted) return;
      setState(() {
        _notice =
            'If an account matches that email, password reset instructions will be sent.';
      });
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

  Future<void> _resetPassword() async {
    final tenant = _tenantController.text.trim();
    if (tenant.isEmpty) {
      setState(() => _error = 'Enter your tenant subdomain.');
      return;
    }
    if (!_resetFormKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await _api.postJson(
        'auth/reset-password',
        principal: ApiPrincipal.tenant,
        tenant: tenant,
        authenticated: false,
        body: {
          'token': _tokenController.text.trim(),
          'newPassword': _newPasswordController.text,
          'subdomain': tenant,
        },
      );
      if (!mounted) return;
      setState(() {
        _passwordReset = true;
        _notice = 'Password updated. Return to sign in with your new password.';
      });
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
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Password recovery'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Request reset'),
              Tab(text: 'Enter reset token'),
            ],
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: MobileLayout.dialogMaxWidth,
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MobileSpacing.lgPlus,
                    MobileSpacing.sectionTop,
                    MobileSpacing.lgPlus,
                    MobileSpacing.buttonVertical,
                  ),
                  child: TextField(
                    controller: _tenantController,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Tenant subdomain',
                    ),
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _RecoveryForm(
                        formKey: _requestFormKey,
                        onSubmit: _requestReset,
                        busy: _busy,
                        error: _error,
                        notice: _notice,
                        heading: 'Request a reset link',
                        explanation:
                            'We’ll email instructions if this address belongs to an account in that tenant.',
                        buttonLabel: 'Send instructions',
                        buttonIcon: Icons.mark_email_unread_outlined,
                        fields: [
                          TextFormField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.done,
                            autofillHints: const [AutofillHints.email],
                            onFieldSubmitted: (_) => _requestReset(),
                            decoration: const InputDecoration(
                              labelText: 'Email',
                            ),
                            validator: (value) {
                              final email = value?.trim() ?? '';
                              return email.contains('@') && email.contains('.')
                                  ? null
                                  : 'Enter a valid email address.';
                            },
                          ),
                        ],
                      ),
                      _RecoveryForm(
                        formKey: _resetFormKey,
                        onSubmit: _resetPassword,
                        busy: _busy,
                        error: _error,
                        notice: _notice,
                        heading: 'Set a new password',
                        explanation:
                            'Paste the reset token from your email and choose a password with at least 12 characters.',
                        buttonLabel: 'Update password',
                        buttonIcon: Icons.lock_reset_outlined,
                        fields: [
                          TextFormField(
                            controller: _tokenController,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Reset token',
                              helperText:
                                  'Paste the full token from the email.',
                            ),
                            validator: (value) {
                              final token = value?.trim() ?? '';
                              return token.length >= 32
                                  ? null
                                  : 'Enter the reset token from your email.';
                            },
                          ),
                          TextFormField(
                            controller: _newPasswordController,
                            obscureText: true,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.newPassword],
                            decoration: const InputDecoration(
                              labelText: 'New password',
                            ),
                            validator: (value) => (value?.length ?? 0) >= 12
                                ? null
                                : 'Use at least 12 characters.',
                          ),
                          TextFormField(
                            controller: _confirmPasswordController,
                            obscureText: true,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _resetPassword(),
                            decoration: const InputDecoration(
                              labelText: 'Confirm new password',
                            ),
                            validator: (value) =>
                                value == _newPasswordController.text
                                ? null
                                : 'Passwords do not match.',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: _passwordReset
            ? SafeArea(
                minimum: const EdgeInsets.all(MobileSpacing.md),
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Return to sign in'),
                ),
              )
            : null,
      ),
    );
  }
}

class _RecoveryForm extends StatelessWidget {
  const _RecoveryForm({
    required this.formKey,
    required this.onSubmit,
    required this.busy,
    required this.error,
    required this.notice,
    required this.heading,
    required this.explanation,
    required this.buttonLabel,
    required this.buttonIcon,
    required this.fields,
  });

  final GlobalKey<FormState> formKey;
  final VoidCallback onSubmit;
  final bool busy;
  final String? error;
  final String? notice;
  final String heading;
  final String explanation;
  final String buttonLabel;
  final IconData buttonIcon;
  final List<Widget> fields;

  @override
  Widget build(BuildContext context) => Form(
    key: formKey,
    child: ListView(
      padding: const EdgeInsets.all(MobileSpacing.lgPlus),
      children: [
        Text(
          heading,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: MobileSpacing.xs),
        Text(
          explanation,
          style: const TextStyle(height: MobileTypography.relaxedLineHeight),
        ),
        const SizedBox(height: MobileSpacing.xl),
        for (final field in fields) ...[
          field,
          const SizedBox(height: MobileSpacing.md),
        ],
        if (error != null) ...[
          _FeedbackBanner(message: error!, isError: true),
          const SizedBox(height: MobileSpacing.md),
        ],
        if (notice != null) ...[
          _FeedbackBanner(message: notice!, isError: false),
          const SizedBox(height: MobileSpacing.md),
        ],
        FilledButton.icon(
          onPressed: busy ? null : onSubmit,
          icon: busy
              ? const SizedBox(
                  width: MobileSpacing.sectionTop,
                  height: MobileSpacing.sectionTop,
                  child: CircularProgressIndicator(
                    strokeWidth: MobileLayout.progressStrokeWidth,
                    color: Colors.white,
                  ),
                )
              : Icon(buttonIcon),
          label: Text(busy ? 'Please wait…' : buttonLabel),
        ),
      ],
    ),
  );
}

class _FeedbackBanner extends StatelessWidget {
  const _FeedbackBanner({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final background = isError
        ? colors.errorContainer
        : colors.secondaryContainer;
    final foreground = isError
        ? colors.onErrorContainer
        : colors.onSecondaryContainer;
    return Container(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(MobileRadius.control),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.check_circle_outline,
            color: foreground,
          ),
          const SizedBox(width: MobileSpacing.buttonVertical),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: foreground,
                height: MobileTypography.bodyLineHeight,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
