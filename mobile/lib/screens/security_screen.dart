import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class SecurityScreen extends StatefulWidget {
  const SecurityScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends State<SecurityScreen> {
  Map<String, dynamic>? _mfaStatus;
  List<Map<String, dynamic>> _linkedAccounts = [];
  String? _provisioningSecret;
  String? _provisioningUri;
  List<String> _backupCodes = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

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
      final results = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'auth/mfa/status',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'auth/oauth/accounts',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      if (!mounted) return;
      if (results[0] is! Map || results[1] is! List<Map<String, dynamic>>) {
        throw const FormatException('Security settings response is invalid.');
      }
      setState(() {
        _mfaStatus = Map<String, dynamic>.from(results[0] as Map);
        _linkedAccounts = results[1] as List<Map<String, dynamic>>;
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

  Future<void> _startEnrollment() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await hospitalityApi.postJson(
        'auth/mfa/enroll/totp',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      if (response is! Map ||
          response['secret'] is! String ||
          response['provisioningUri'] is! String) {
        throw const FormatException(
          'MFA enrollment did not return a provisioning key.',
        );
      }
      if (!mounted) return;
      setState(() {
        _provisioningSecret = response['secret'] as String;
        _provisioningUri = response['provisioningUri'] as String;
        _backupCodes = [];
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmEnrollment() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Confirm authenticator code'),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            maxLength: 6,
            onChanged: (_) => setDialogState(() {}),
            decoration: const InputDecoration(labelText: '6-digit code'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: controller.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (code == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await hospitalityApi.postJson(
        'auth/mfa/enroll/totp/confirm',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'code': code},
      );
      if (response is! Map || response['backupCodes'] is! List) {
        throw const FormatException(
          'MFA confirmation did not return backup codes.',
        );
      }
      if (!mounted) return;
      setState(() {
        _backupCodes = (response['backupCodes'] as List)
            .whereType<String>()
            .toList();
        _provisioningSecret = null;
        _provisioningUri = null;
      });
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disableMfa() async {
    final controller = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Disable MFA'),
          content: TextField(
            controller: controller,
            obscureText: true,
            onChanged: (_) => setDialogState(() {}),
            decoration: const InputDecoration(labelText: 'Current password'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: controller.text.isEmpty
                  ? null
                  : () => Navigator.pop(context, controller.text),
              child: const Text('Disable'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (password == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await hospitalityApi.postJson(
        'auth/mfa/disable',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'currentPassword': password},
      );
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _regenerateBackupCodes() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await hospitalityApi.postJson(
        'auth/mfa/backup-codes/regenerate',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      if (response is! Map || response['backupCodes'] is! List) {
        throw const FormatException(
          'Backup-code regeneration returned an invalid response.',
        );
      }
      if (!mounted) return;
      setState(() {
        _backupCodes = (response['backupCodes'] as List)
            .whereType<String>()
            .toList();
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlinkAccount(Map<String, dynamic> account) async {
    final id = _string(account, 'id');
    final provider = (_string(account, 'provider') ?? 'provider').toLowerCase();
    if (id == null) return;
    if (provider == 'google') {
      setState(() => _error = 'A linked Google account cannot be changed.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Unlink ${_string(account, 'provider') ?? 'account'}?'),
        content: const Text(
          'This account will no longer be usable as a sign-in provider.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Unlink'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await hospitalityApi.deleteJson(
        'auth/oauth/accounts/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connectGoogle() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final uri = Uri.parse('hospitalityos://auth/link-callback/google');
      final response = await hospitalityApi.postJson(
        'auth/oauth/google/link/authorize-url',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'redirectUri': uri.toString()},
      );
      if (response is! Map || response['url'] is! String) {
        throw const FormatException(
          'Google linking did not return an authorization URL.',
        );
      }
      final authorizationUri = Uri.tryParse(response['url'] as String);
      if (authorizationUri == null ||
          !await launchUrl(
            authorizationUri,
            mode: LaunchMode.externalApplication,
          )) {
        throw const FormatException(
          'Could not open the Google authorization page.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _mfaStatus?['isEnabled'] == true;
    final remainingBackupCodes = _mfaStatus?['remainingBackupCodes'] is num
        ? (_mfaStatus!['remainingBackupCodes'] as num).toInt()
        : null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Security'),
        actions: [
          IconButton(
            tooltip: 'Refresh security',
            onPressed: _loading || _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(MobileSpacing.fieldInset),
                children: [
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: MobileSpacing.sm),
                      padding: const EdgeInsets.all(MobileSpacing.sm),
                      decoration: BoxDecoration(
                        color: MobilePalette.errorSurface,
                        borderRadius: BorderRadius.circular(
                          MobileRadius.control,
                        ),
                        border: Border.all(
                          color: MobilePalette.errorSurfaceBorder,
                        ),
                      ),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: MobilePalette.errorText),
                      ),
                    ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Authenticator app (TOTP)',
                            style: TextStyle(
                              color: enamel,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: MobileSpacing.xxs),
                          Text(
                            enabled
                                ? 'Enabled · ${remainingBackupCodes ?? 0} backup codes left'
                                : 'Not enabled',
                            style: const TextStyle(
                              color: MobilePalette.mutedText,
                            ),
                          ),
                          if (_backupCodes.isNotEmpty) ...[
                            const SizedBox(
                              height: MobileSpacing.buttonVertical,
                            ),
                            const Text(
                              'Save these backup codes now.',
                              style: TextStyle(
                                color: MobilePalette.warningText,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: MobileSpacing.xxsPlus),
                            for (final code in _backupCodes)
                              SelectableText(
                                code,
                                style: const TextStyle(fontFamily: 'monospace'),
                              ),
                          ],
                          if (_provisioningSecret != null) ...[
                            const SizedBox(
                              height: MobileSpacing.buttonVertical,
                            ),
                            QrImageView(
                              data: _provisioningUri!,
                              size: MobileLayout.qrCodeSize,
                              semanticsLabel: 'Authenticator setup QR code',
                            ),
                            const SizedBox(
                              height: MobileSpacing.buttonVertical,
                            ),
                            const Text(
                              'Enter this key manually in your authenticator app:',
                              style: TextStyle(color: MobilePalette.mutedText),
                            ),
                            SelectableText(
                              _provisioningSecret!,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (_provisioningUri != null)
                              Text(
                                _provisioningUri!,
                                style: const TextStyle(
                                  fontSize: MobileTypography.caption,
                                  color: MobilePalette.mutedText,
                                ),
                              ),
                            const SizedBox(height: MobileSpacing.xs),
                            FilledButton(
                              onPressed: _busy ? null : _confirmEnrollment,
                              child: const Text('Confirm authenticator code'),
                            ),
                          ],
                          const SizedBox(height: MobileSpacing.buttonVertical),
                          if (!enabled && _provisioningSecret == null)
                            FilledButton.icon(
                              onPressed: _busy ? null : _startEnrollment,
                              icon: const Icon(Icons.security_outlined),
                              label: const Text('Enable MFA'),
                            ),
                          if (enabled) ...[
                            OutlinedButton.icon(
                              onPressed: _busy ? null : _regenerateBackupCodes,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Regenerate backup codes'),
                            ),
                            const SizedBox(height: MobileSpacing.xs),
                            TextButton.icon(
                              onPressed: _busy ? null : _disableMfa,
                              icon: const Icon(Icons.phonelink_off_outlined),
                              label: const Text('Disable MFA'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: MobileSpacing.fieldInset),
                  Text(
                    'Connected sign-in providers',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: MobileSpacing.xs),
                  if (_linkedAccounts.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(MobileSpacing.fieldInset),
                        child: Text(
                          'No linked sign-in accounts.',
                          style: TextStyle(color: MobilePalette.mutedText),
                        ),
                      ),
                    )
                  else
                    for (final account in _linkedAccounts) ...[
                      Card(
                        child: ListTile(
                          title: Text(
                            _string(account, 'provider') ?? 'Provider',
                            style: const TextStyle(
                              color: enamel,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            _string(account, 'email') ?? 'Email unavailable',
                          ),
                          trailing:
                              (_string(account, 'provider') ?? '')
                                      .toLowerCase() ==
                                  'google'
                              ? const Text(
                                  'Locked',
                                  style: TextStyle(
                                    color: MobilePalette.mutedText,
                                  ),
                                )
                              : IconButton(
                                  tooltip: 'Unlink account',
                                  onPressed: _busy
                                      ? null
                                      : () => _unlinkAccount(account),
                                  icon: const Icon(Icons.link_off_outlined),
                                ),
                        ),
                      ),
                      const SizedBox(height: MobileSpacing.xs),
                    ],
                  const SizedBox(height: MobileSpacing.xs),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _connectGoogle,
                    icon: const Icon(Icons.link_outlined),
                    label: const Text('Connect Google'),
                  ),
                ],
              ),
            ),
    );
  }
}

String? _string(Map<String, dynamic> record, String key) {
  final value = record[key];
  return value?.toString();
}
