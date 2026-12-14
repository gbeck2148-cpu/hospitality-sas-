import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/supplier.dart';
import 'purchase_orders_screen.dart';
import 'procurement_requisitions_screen.dart';
import 'procurement_policies_screen.dart';
import '../ui/mobile_theme.dart';

class SupplierDirectoryScreen extends StatefulWidget {
  const SupplierDirectoryScreen({
    super.key,
    required this.session,
    this.venueId,
  });

  final MobileSession session;
  final String? venueId;

  @override
  State<SupplierDirectoryScreen> createState() =>
      _SupplierDirectoryScreenState();
}

class _SupplierDirectoryScreenState extends State<SupplierDirectoryScreen> {
  List<Supplier> _suppliers = [];
  String _search = '';
  String? _error;
  bool _canManage = false;
  bool _loading = true;
  bool _creating = false;

  List<Supplier> get _visibleSuppliers {
    final query = _search.trim().toLowerCase();
    if (query.isEmpty) return _suppliers;
    return _suppliers.where((supplier) {
      final values = [
        supplier.name,
        supplier.contactName,
        supplier.email,
        supplier.phone,
        supplier.address,
      ];
      return values.whereType<String>().any(
        (value) => value.toLowerCase().contains(query),
      );
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool showLoading = true}) async {
    if (!mounted) return;
    setState(() {
      if (showLoading) _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'auth/me',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'suppliers?activeOnly=true&page=1&pageSize=100',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      final identity = results[0];
      if (identity is! Map) {
        throw const FormatException('The account response is invalid.');
      }
      final role = _stringValue(identity, 'role');
      final suppliers = (results[1] as List<Map<String, dynamic>>)
          .map(Supplier.fromJson)
          .toList();
      if (!mounted) return;
      setState(() {
        _canManage = role == 'Owner' || role == 'Manager';
        _suppliers = suppliers;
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

  Future<void> _addSupplier() async {
    final draft = await showModalBottomSheet<_SupplierDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _SupplierForm(),
    );
    if (!mounted || draft == null) return;

    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      await hospitalityApi.postJson(
        'suppliers',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: supplierCreatePayload(
          name: draft.name,
          contactName: draft.contactName,
          email: draft.email,
          phone: draft.phone,
          address: draft.address,
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Supplier created.')));
      await _load(showLoading: false);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Suppliers'),
      actions: [
        IconButton(
          tooltip: 'Refresh suppliers',
          onPressed: _loading ? null : () => _load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: () => _load(showLoading: false),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          MobileSpacing.sectionTop,
          MobileSpacing.sectionTop,
          MobileSpacing.sectionTop,
          MobileSpacing.xlPlus,
        ),
        children: [
          Text(
            'Supplier directory',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: enamel,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: MobileSpacing.dense),
          Text(
            'Find supplier contacts and add vendors for purchasing.',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: MobilePalette.mutedText),
          ),
          const SizedBox(height: MobileSpacing.md),
          if (_canManage)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _creating ? null : _addSupplier,
                icon: _creating
                    ? const SizedBox(
                        width: MobileSpacing.sectionTop,
                        height: MobileSpacing.sectionTop,
                        child: CircularProgressIndicator(
                          strokeWidth: MobileLayout.progressStrokeWidth,
                        ),
                      )
                    : const Icon(Icons.add),
                label: Text(_creating ? 'Creating…' : 'Add supplier'),
              ),
            )
          else if (!_loading && _error == null)
            const _SupplierNotice(
              icon: Icons.lock_outline,
              message: 'Only owners and managers can add suppliers.',
            ),
          if (_error != null) ...[
            const SizedBox(height: MobileSpacing.sm),
            _SupplierNotice(
              icon: Icons.error_outline,
              message: _error!,
              isError: true,
            ),
            const SizedBox(height: MobileSpacing.xs),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => _load(),
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ),
          ],
          const SizedBox(height: MobileSpacing.sm),
          Card(
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: MobilePalette.strongInfoSurface,
                child: Icon(Icons.receipt_long_outlined, color: indigo),
              ),
              title: const Text('Purchase orders'),
              subtitle: const Text(
                'Create, submit, receive, and cancel venue orders',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PurchaseOrdersScreen(
                    session: widget.session,
                    venueId: widget.venueId,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.sm),
          Card(
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: MobilePalette.successContainer,
                child: Icon(
                  Icons.fact_check_outlined,
                  color: MobilePalette.strongSuccessText,
                ),
              ),
              title: const Text('Requisitions & approvals'),
              subtitle: const Text(
                'Request venue inventory and review approval steps',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ProcurementRequisitionsScreen(
                    session: widget.session,
                    venueId: widget.venueId,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.sm),
          Card(
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: MobilePalette.warningSurfaceBright,
                child: Icon(
                  Icons.rule_outlined,
                  color: MobilePalette.alternateWarningText,
                ),
              ),
              title: const Text('Approval rules & delegations'),
              subtitle: const Text(
                'Configure procurement approval thresholds and delegates',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ProcurementPoliciesScreen(
                    session: widget.session,
                    venueId: widget.venueId,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.sm),
          TextField(
            onChanged: (value) => setState(() => _search = value),
            decoration: const InputDecoration(
              hintText: 'Search suppliers',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: MobileSpacing.fieldInset),
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(top: MobileSpacing.xxxlWide),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error == null && _visibleSuppliers.isEmpty)
            _SupplierNotice(
              icon: _suppliers.isEmpty
                  ? Icons.local_shipping_outlined
                  : Icons.search_off,
              message: _suppliers.isEmpty
                  ? 'No suppliers yet. Add a supplier to start managing purchasing.'
                  : 'No suppliers match “$_search”.',
            )
          else
            for (final supplier in _visibleSuppliers) ...[
              _SupplierCard(supplier: supplier),
              const SizedBox(height: MobileSpacing.xsPlus),
            ],
        ],
      ),
    ),
  );
}

class _SupplierDraft {
  const _SupplierDraft({
    required this.name,
    required this.contactName,
    required this.email,
    required this.phone,
    required this.address,
  });

  final String name;
  final String contactName;
  final String email;
  final String phone;
  final String address;
}

class _SupplierForm extends StatefulWidget {
  const _SupplierForm();

  @override
  State<_SupplierForm> createState() => _SupplierFormState();
}

class _SupplierFormState extends State<_SupplierForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _contact = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _email.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        MobileSpacing.lg,
        MobileSpacing.xs,
        MobileSpacing.lg,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add supplier',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: MobileSpacing.md),
              TextFormField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Supplier name',
                  hintText: 'Required',
                ),
                validator: (value) => value?.trim().isNotEmpty == true
                    ? null
                    : 'Enter a supplier name.',
              ),
              const SizedBox(height: MobileSpacing.buttonVertical),
              TextFormField(
                controller: _contact,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Contact name'),
              ),
              const SizedBox(height: MobileSpacing.buttonVertical),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
                validator: (value) {
                  final email = value?.trim() ?? '';
                  if (email.isNotEmpty &&
                      !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
                    return 'Enter a valid email address.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: MobileSpacing.buttonVertical),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone'),
              ),
              const SizedBox(height: MobileSpacing.buttonVertical),
              TextFormField(
                controller: _address,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Address'),
              ),
              const SizedBox(height: MobileSpacing.sectionTop),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Dismiss'),
                  ),
                  const SizedBox(width: MobileSpacing.xs),
                  FilledButton(
                    onPressed: () {
                      if (!_formKey.currentState!.validate()) return;
                      Navigator.pop(
                        context,
                        _SupplierDraft(
                          name: _name.text.trim(),
                          contactName: _contact.text,
                          email: _email.text,
                          phone: _phone.text,
                          address: _address.text,
                        ),
                      );
                    },
                    child: const Text('Create'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _SupplierCard extends StatelessWidget {
  const _SupplierCard({required this.supplier});

  final Supplier supplier;

  @override
  Widget build(BuildContext context) {
    final details = [
      supplier.contactName,
      supplier.email,
      supplier.phone,
      supplier.address,
    ].whereType<String>().where((value) => value.trim().isNotEmpty).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.fieldInset),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const CircleAvatar(
              backgroundColor: MobilePalette.strongInfoSurface,
              child: Icon(Icons.local_shipping_outlined, color: indigo),
            ),
            const SizedBox(width: MobileSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    supplier.name,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: MobileSpacing.dense),
                    for (final detail in details)
                      Padding(
                        padding: const EdgeInsets.only(
                          top: MobileSpacing.micro,
                        ),
                        child: Text(
                          detail,
                          style: const TextStyle(
                            color: MobilePalette.mutedText,
                            height: MobileTypography.compactLineHeight,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SupplierNotice extends StatelessWidget {
  const _SupplierNotice({
    required this.icon,
    required this.message,
    this.isError = false,
  });

  final IconData icon;
  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final color = isError
        ? Theme.of(context).colorScheme.error
        : MobilePalette.mutedText;
    return Container(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(MobileRadius.compactLarge),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: MobileIconSize.medium),
          const SizedBox(width: MobileSpacing.buttonVertical),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: color,
                height: MobileTypography.bodyLineHeight,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String? _stringValue(Map value, String key) {
  final item = value[key];
  return item is String && item.isNotEmpty ? item : null;
}
