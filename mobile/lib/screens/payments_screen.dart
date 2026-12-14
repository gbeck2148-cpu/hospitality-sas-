import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/idempotency_key.dart';
import '../ui/mobile_theme.dart';

class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({
    super.key,
    required this.session,
    this.initialTab = 0,
    this.accountManagement = false,
  });

  final MobileSession session;
  final int initialTab;
  final bool accountManagement;

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late int _selectedTab;
  Map<String, dynamic>? _account;
  List<Map<String, dynamic>> _payments = [];
  List<Map<String, dynamic>> _transfers = [];
  List<Map<String, dynamic>> _payouts = [];
  List<Map<String, dynamic>> _settlements = [];
  List<Map<String, dynamic>> _beneficiaries = [];
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _partners = [];
  List<Map<String, dynamic>> _financeAccounts = [];
  Map<String, dynamic> _accountingMapping = {};
  Map<String, dynamic> _mealBookingMapping = {};
  String? _pendingPayoutIdempotencyKey;
  String? _pendingPayoutFingerprint;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  static const _paymentMappingFields = <_PaymentMappingField>[
    _PaymentMappingField(
      'collectionAssetAccountId',
      'Collection clearing asset',
      [('Asset', 'Debit')],
    ),
    _PaymentMappingField(
      'collectionCounterAccountId',
      'Collection counter-account',
      [('Asset', 'Debit'), ('Liability', 'Credit'), ('Revenue', 'Credit')],
    ),
    _PaymentMappingField('payoutAssetAccountId', 'Payout clearing asset', [
      ('Asset', 'Debit'),
    ]),
    _PaymentMappingField('payoutCounterAccountId', 'Payout counter-account', [
      ('Expense', 'Debit'),
      ('Liability', 'Credit'),
    ]),
    _PaymentMappingField('refundAccountId', 'Refund / contra-revenue account', [
      ('Expense', 'Debit'),
      ('Revenue', 'Credit'),
    ]),
    _PaymentMappingField(
      'providerFeeExpenseAccountId',
      'Provider fee expense',
      [('Expense', 'Debit')],
    ),
    _PaymentMappingField('salesRevenueAccountId', 'Order sales revenue', [
      ('Revenue', 'Credit'),
    ]),
    _PaymentMappingField(
      'salesTaxLiabilityAccountId',
      'Order sales tax payable',
      [('Liability', 'Credit')],
    ),
    _PaymentMappingField('tipsPayableAccountId', 'Tips payable', [
      ('Liability', 'Credit'),
    ]),
    _PaymentMappingField('salesDiscountAccountId', 'Order discounts', [
      ('Revenue', 'Credit'),
    ]),
    _PaymentMappingField('inventoryAssetAccountId', 'Inventory asset', [
      ('Asset', 'Debit'),
    ]),
    _PaymentMappingField('costOfGoodsSoldAccountId', 'Cost of goods sold', [
      ('Expense', 'Debit'),
    ]),
    _PaymentMappingField('cashTenderAccountId', 'Cash tender asset', [
      ('Asset', 'Debit'),
    ]),
    _PaymentMappingField('bankTenderAccountId', 'Bank transfer tender asset', [
      ('Asset', 'Debit'),
    ]),
    _PaymentMappingField(
      'reservationDepositLiabilityAccountId',
      'Reservation deposit liability',
      [('Liability', 'Credit')],
    ),
    _PaymentMappingField('giftCardLiabilityAccountId', 'Gift-card liability', [
      ('Liability', 'Credit'),
    ]),
  ];

  static const _mealMappingFields = <_PaymentMappingField>[
    _PaymentMappingField(
      'collectionAccountId',
      'Meal payment collection asset',
      [('Asset', 'Debit')],
    ),
    _PaymentMappingField(
      'prepaidLiabilityAccountId',
      'Prepaid meal-credit liability',
      [('Liability', 'Credit')],
    ),
    _PaymentMappingField('receivableAccountId', 'Postpaid meal receivable', [
      ('Asset', 'Debit'),
    ]),
    _PaymentMappingField('mealRevenueAccountId', 'Meal service revenue', [
      ('Revenue', 'Credit'),
    ]),
  ];

  Map<String, dynamic> get _accountDetails {
    final account = _account?['account'];
    return account is Map
        ? Map<String, dynamic>.from(account)
        : <String, dynamic>{};
  }

  String get _payoutCurrency =>
      _text(_accountDetails, 'payoutCurrency') ??
      _text(_accountDetails, 'collectionCurrency') ??
      '';

  String? _partnerCode(Map<String, dynamic> partner) =>
      _text(partner, 'paypartnerCode') ?? _text(partner, 'code');

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab.clamp(0, 6);
    _tabs = TabController(length: 7, initialIndex: _selectedTab, vsync: this)
      ..addListener(_onTabChanged);
    _load();
  }

  @override
  void dispose() {
    _tabs
      ..removeListener(_onTabChanged)
      ..dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (mounted && _selectedTab != _tabs.index) {
      setState(() => _selectedTab = _tabs.index);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'payment-accounts',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'payments?page=1&pageSize=50',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'payment-accounts/transfers',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: const {'limit': '50'},
        ),
        hospitalityApi.getRows(
          'payment-accounts/payouts',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: const {'limit': '50'},
        ),
        hospitalityApi.getRows(
          'payment-accounts/settlements',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: const {'limit': '50'},
        ),
        hospitalityApi.getRows(
          'payment-accounts/beneficiaries',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'venues',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'payment-accounts/partners',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getJson(
          'payment-accounts/accounting-mapping',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getJson(
          'payment-accounts/meal-booking-accounting-mapping',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'finance/accounts',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _account = responses[0] is Map
            ? Map<String, dynamic>.from(responses[0] as Map)
            : null;
        _payments = responses[1] as List<Map<String, dynamic>>;
        _transfers = responses[2] as List<Map<String, dynamic>>;
        _payouts = responses[3] as List<Map<String, dynamic>>;
        _settlements = responses[4] as List<Map<String, dynamic>>;
        _beneficiaries = responses[5] as List<Map<String, dynamic>>;
        _venues = responses[6] as List<Map<String, dynamic>>;
        _partners = responses[7] as List<Map<String, dynamic>>;
        _accountingMapping = responses[8] is Map
            ? Map<String, dynamic>.from(responses[8] as Map)
            : {};
        _mealBookingMapping = responses[9] is Map
            ? Map<String, dynamic>.from(responses[9] as Map)
            : {};
        _financeAccounts = responses[10] as List<Map<String, dynamic>>;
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

  Future<bool> _runAction(
    Future<dynamic> Function() action,
    String successMessage,
  ) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      await _load();
      if (!mounted) return false;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
      return true;
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _syncAccount() async {
    await _runAction(
      () => hospitalityApi.postJson(
        'payment-accounts/sync',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      'Payment account balances synced.',
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refreshPayment(Map<String, dynamic> payment) async {
    final id = _text(payment, 'id');
    if (id == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'payments/$id/refresh',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      'Payment status refreshed.',
    );
  }

  Future<void> _confirmLatePayment(Map<String, dynamic> payment) async {
    final id = _text(payment, 'id');
    if (id == null) return;
    final controller = TextEditingController();
    final reference = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm late success'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Provider reference'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reference == null || reference.isEmpty) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'payments/$id/confirm-late-success',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'providerReference': reference},
      ),
      'Late payment confirmed.',
    );
  }

  Future<void> _transferFunds() async {
    final amountController = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Transfer collection to payout'),
        content: TextField(
          controller: amountController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Amount'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, amountController.text.trim()),
            child: const Text('Transfer'),
          ),
        ],
      ),
    );
    final amount = double.tryParse(amountController.text.trim());
    amountController.dispose();
    if (!mounted) return;
    if (result == null) return;
    if (amount == null || amount <= 0) {
      _showMessage('Enter an amount greater than zero.');
      return;
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm money transfer'),
        content: Text(
          'Transfer ${_text(_accountDetails, 'collectionCurrency') ?? 'the account currency'} '
          '$amount from Collection to Payout? This moves real funds between provider accounts.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm transfer'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (approved != true) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'payment-accounts/transfer',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'amount': amount,
          'fromAccountType': 'collection',
          'toAccountType': 'payout',
        },
      ),
      'Collection-to-payout transfer completed.',
    );
  }

  Future<void> _initiatePayout() async {
    if (_payoutCurrency.isEmpty) {
      _showMessage(
        'Configure the tenant payout currency before initiating a payout.',
      );
      return;
    }
    final activeBeneficiaries = _beneficiaries
        .where(
          (beneficiary) =>
              beneficiary['isActive'] == true &&
              (_text(beneficiary, 'category') ?? '').toLowerCase() != 'salary',
        )
        .toList();
    if (_venues.isEmpty) {
      _showMessage('Add a venue before initiating a payout.');
      return;
    }
    if (activeBeneficiaries.isEmpty) {
      _showMessage(
        'Add an active payout beneficiary before initiating a payout.',
      );
      return;
    }
    final amountController = TextEditingController();
    final narrationController = TextEditingController();
    String? beneficiaryId;
    String? venueId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Initiate payout'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amountController,
                  onChanged: (_) => setDialogState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Amount'),
                ),
                TextField(
                  controller: narrationController,
                  decoration: const InputDecoration(labelText: 'Narration'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: venueId,
                  decoration: const InputDecoration(labelText: 'Venue'),
                  items: [
                    for (final venue in _venues)
                      DropdownMenuItem(
                        value: _text(venue, 'id'),
                        child: Text(
                          _text(venue, 'name') ??
                              _text(venue, 'displayName') ??
                              'Venue',
                        ),
                      ),
                  ],
                  onChanged: (value) => setDialogState(() => venueId = value),
                ),
                DropdownButtonFormField<String>(
                  initialValue: beneficiaryId,
                  decoration: const InputDecoration(labelText: 'Beneficiary'),
                  items: [
                    for (final beneficiary in activeBeneficiaries)
                      DropdownMenuItem(
                        value: _text(beneficiary, 'id'),
                        child: Text(
                          _text(beneficiary, 'label') ??
                              _text(beneficiary, 'accountName') ??
                              'Beneficiary',
                        ),
                      ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => beneficiaryId = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                const Text(
                  'Payouts send real money to the selected beneficiary. '
                  'Salary payments must be made through Payroll.',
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
                  double.tryParse(amountController.text.trim()) == null ||
                      double.parse(amountController.text.trim()) <= 0 ||
                      venueId == null ||
                      beneficiaryId == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Initiate'),
            ),
          ],
        ),
      ),
    );
    final amount = double.tryParse(amountController.text.trim());
    final narration = narrationController.text.trim();
    amountController.dispose();
    narrationController.dispose();
    if (!mounted) return;
    if (confirmed != true) return;
    if (amount == null ||
        amount <= 0 ||
        venueId == null ||
        beneficiaryId == null) {
      _showMessage('Choose a venue and beneficiary, and enter a valid amount.');
      return;
    }
    final beneficiary = activeBeneficiaries.firstWhere(
      (item) => _text(item, 'id') == beneficiaryId,
    );
    final amountConfirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm live payout'),
        content: Text(
          'Send $_payoutCurrency $amount to '
          '${_text(beneficiary, 'label') ?? _text(beneficiary, 'accountName') ?? 'the selected beneficiary'} '
          'for ${_text(_venues.firstWhere((venue) => _text(venue, 'id') == venueId), 'name') ?? 'the selected venue'}? '
          'This submits a real payout to the payment provider.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit payout'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (amountConfirmed != true) return;
    final fingerprint = '$venueId|$beneficiaryId|$amount|$narration';
    final idempotencyKey =
        _pendingPayoutIdempotencyKey != null &&
            fingerprint == _pendingPayoutFingerprint
        ? _pendingPayoutIdempotencyKey!
        : newIdempotencyKey();
    _pendingPayoutIdempotencyKey = idempotencyKey;
    _pendingPayoutFingerprint = fingerprint;
    final succeeded = await _runAction(
      () => hospitalityApi.postJson(
        'payment-accounts/payouts',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'idempotencyKey': idempotencyKey,
          'amount': amount,
          'narration': narration.isEmpty ? null : narration,
          'beneficiaryId': beneficiaryId,
          'venueId': venueId,
        },
      ),
      'Payout initiated.',
    );
    if (succeeded) {
      _pendingPayoutIdempotencyKey = null;
      _pendingPayoutFingerprint = null;
    }
  }

  Future<void> _refreshPayout(Map<String, dynamic> payout) async {
    final id = _text(payout, 'id');
    if (id == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'payment-accounts/payouts/$id/refresh',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      'Payout status refreshed.',
    );
  }

  Future<void> _editBeneficiary([Map<String, dynamic>? beneficiary]) async {
    if (_payoutCurrency.isEmpty) {
      _showMessage(
        'Configure the tenant payout currency before adding a beneficiary.',
      );
      return;
    }
    final isEditing = beneficiary != null;
    final savedCategory = _text(beneficiary ?? {}, 'category') ?? '';
    String? categoryType = isEditing && savedCategory.isNotEmpty
        ? switch (savedCategory.toLowerCase()) {
            'supplier' => 'supplier',
            'delivery' => 'delivery',
            _ => 'other',
          }
        : null;
    final categoryController = TextEditingController(
      text: categoryType == 'other' ? savedCategory : '',
    );
    final labelController = TextEditingController(
      text: _text(beneficiary ?? {}, 'label') ?? '',
    );
    final accountNameController = TextEditingController(
      text: _text(beneficiary ?? {}, 'accountName') ?? '',
    );
    final accountNumberController = TextEditingController();
    String? accountType = _text(
      beneficiary ?? {},
      'accountType',
    )?.toLowerCase();
    String? partnerCode = _text(beneficiary ?? {}, 'paypartnerCode');
    List<Map<String, dynamic>> matchingPartners() => accountType == null
        ? []
        : _partners
              .where(
                (partner) =>
                    (_text(partner, 'transType') ?? '').toLowerCase() ==
                    (accountType == 'bank' ? 'bank' : 'momo'),
              )
              .toList();
    if (!matchingPartners().any(
      (partner) => _partnerCode(partner) == partnerCode,
    )) {
      partnerCode = null;
    }

    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(isEditing ? 'Edit beneficiary' : 'Add beneficiary'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: categoryType,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: const [
                    DropdownMenuItem(
                      value: 'supplier',
                      child: Text('Supplier'),
                    ),
                    DropdownMenuItem(
                      value: 'delivery',
                      child: Text('Delivery'),
                    ),
                    DropdownMenuItem(value: 'other', child: Text('Other')),
                  ],
                  onChanged: (value) => setDialogState(() {
                    categoryType = value;
                  }),
                ),
                if (categoryType == 'other')
                  TextField(
                    controller: categoryController,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Custom category',
                    ),
                  ),
                TextField(
                  controller: labelController,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(labelText: 'Label'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: accountType,
                  decoration: const InputDecoration(labelText: 'Account type'),
                  items: const [
                    DropdownMenuItem(
                      value: 'momo',
                      child: Text('Mobile money'),
                    ),
                    DropdownMenuItem(value: 'bank', child: Text('Bank')),
                  ],
                  onChanged: (value) => setDialogState(() {
                    accountType = value;
                    partnerCode = null;
                  }),
                ),
                DropdownButtonFormField<String>(
                  initialValue: partnerCode,
                  decoration: const InputDecoration(labelText: 'Provider'),
                  items: [
                    for (final partner in matchingPartners())
                      DropdownMenuItem(
                        value: _partnerCode(partner),
                        child: Text(_text(partner, 'name') ?? 'Provider'),
                      ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => partnerCode = value),
                ),
                if (accountType != null && matchingPartners().isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: MobileSpacing.xs),
                    child: Text(
                      'No providers are available for this account type. '
                      'Configure a payout provider, then try again.',
                    ),
                  ),
                TextField(
                  controller: accountNameController,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Account holder name',
                  ),
                ),
                TextField(
                  controller: accountNumberController,
                  onChanged: (_) => setDialogState(() {}),
                  keyboardType: TextInputType.text,
                  decoration: InputDecoration(
                    labelText: isEditing
                        ? 'New account number (optional)'
                        : 'Account number',
                    helperText: isEditing
                        ? 'Leave blank to keep the saved number.'
                        : null,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed:
                  categoryType == null ||
                      (categoryType == 'other' &&
                          categoryController.text.trim().isEmpty) ||
                      labelController.text.trim().isEmpty ||
                      accountType == null ||
                      partnerCode == null ||
                      accountNameController.text.trim().isEmpty ||
                      (!isEditing &&
                          accountNumberController.text.trim().isEmpty)
                  ? null
                  : () => Navigator.pop(context, {
                      'category': categoryType == 'other'
                          ? categoryController.text.trim()
                          : categoryType,
                      'label': labelController.text.trim(),
                      'accountType': accountType!,
                      'partnerCode': partnerCode!,
                      'accountName': accountNameController.text.trim(),
                      'accountNumber': accountNumberController.text.trim(),
                    }),
              child: Text(isEditing ? 'Save changes' : 'Add beneficiary'),
            ),
          ],
        ),
      ),
    );
    categoryController.dispose();
    labelController.dispose();
    accountNameController.dispose();
    accountNumberController.dispose();
    if (values == null) return;
    if (values['category']!.isEmpty ||
        values['label']!.isEmpty ||
        values['partnerCode']!.isEmpty ||
        values['accountName']!.isEmpty ||
        (!isEditing && values['accountNumber']!.isEmpty)) {
      _showMessage(
        'Enter a category, label, provider, account holder, and account number.',
      );
      return;
    }
    final id = _text(beneficiary ?? {}, 'id');
    await _runAction(
      () => isEditing
          ? hospitalityApi.putJson(
              'payment-accounts/beneficiaries/$id',
              principal: ApiPrincipal.tenant,
              tenant: widget.session.tenant,
              body: {
                'category': values['category'],
                'label': values['label'],
                'partnerCode': values['partnerCode'],
                'accountType': values['accountType'],
                'accountName': values['accountName'],
                'accountNumber': values['accountNumber']!.isEmpty
                    ? null
                    : values['accountNumber'],
                'currency': _payoutCurrency,
              },
            )
          : hospitalityApi.postJson(
              'payment-accounts/beneficiaries',
              principal: ApiPrincipal.tenant,
              tenant: widget.session.tenant,
              body: {
                'category': values['category'],
                'label': values['label'],
                'partnerCode': values['partnerCode'],
                'accountType': values['accountType'],
                'accountName': values['accountName'],
                'accountNumber': values['accountNumber'],
                'currency': _payoutCurrency,
              },
            ),
      isEditing ? 'Beneficiary updated.' : 'Beneficiary added.',
    );
  }

  Future<void> _setBeneficiaryActive(
    Map<String, dynamic> beneficiary,
    bool isActive,
  ) async {
    final id = _text(beneficiary, 'id');
    if (id == null) return;
    if (!isActive) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Deactivate beneficiary?'),
          content: Text(
            'Payouts will no longer be sent to '
            '${_text(beneficiary, 'label') ?? 'this beneficiary'}.',
          ),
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
    }
    await _runAction(
      () => hospitalityApi.putJson(
        'payment-accounts/beneficiaries/$id/active',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'isActive': isActive},
      ),
      isActive ? 'Beneficiary activated.' : 'Beneficiary deactivated.',
    );
  }

  Widget _beneficiariesTab() {
    final editableBeneficiaries = _beneficiaries
        .where(
          (beneficiary) =>
              (_text(beneficiary, 'category') ?? '').toLowerCase() != 'salary',
        )
        .toList();
    return ListView(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _saving ? null : () => _editBeneficiary(),
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Add beneficiary'),
          ),
        ),
        const SizedBox(height: MobileSpacing.xs),
        if (editableBeneficiaries.isEmpty)
          const _PaymentEmpty(
            'No payout beneficiaries yet. Add one to enable payouts.',
          )
        else
          for (final beneficiary in editableBeneficiaries) ...[
            Card(
              child: ListTile(
                title: Text(
                  _text(beneficiary, 'label') ??
                      _text(beneficiary, 'accountName') ??
                      'Beneficiary',
                ),
                subtitle: Text(
                  '${_text(beneficiary, 'category') ?? 'Other'} · '
                  '${_text(beneficiary, 'accountType') ?? ''} · '
                  '${_text(beneficiary, 'accountNumberMasked') ?? '••••'}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Edit beneficiary',
                      onPressed: _saving
                          ? null
                          : () => _editBeneficiary(beneficiary),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    Switch(
                      value: beneficiary['isActive'] == true,
                      onChanged: _saving
                          ? null
                          : (value) =>
                                _setBeneficiaryActive(beneficiary, value),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: MobileSpacing.xs),
          ],
      ],
    );
  }

  Widget _accountSelector(
    _PaymentMappingField field,
    Map<String, dynamic> mapping,
  ) {
    final options = _financeAccounts.where((account) {
      return account['isActive'] == true &&
          account['venueId'] == null &&
          field.accepts(account);
    }).toList();
    final savedId = _text(mapping, field.key);
    final selectedId = options.any((account) => _text(account, 'id') == savedId)
        ? savedId
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: MobileSpacing.sm),
      child: DropdownButtonFormField<String>(
        initialValue: selectedId,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: field.label,
          helperText: options.isEmpty
              ? 'No active tenant-wide accounts match this mapping.'
              : null,
        ),
        items: [
          for (final account in options)
            if (_text(account, 'id') case final id?)
              DropdownMenuItem(
                value: id,
                child: Text(
                  [_text(account, 'code'), _text(account, 'name')]
                      .whereType<String>()
                      .where((value) => value.isNotEmpty)
                      .join(' · '),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
        ],
        onChanged: _saving || options.isEmpty
            ? null
            : (value) => setState(() => mapping[field.key] = value),
      ),
    );
  }

  String _reconciliationMessage(dynamic result) {
    if (result is! Map ||
        result['journalsCreated'] is! num ||
        result['errors'] is! List ||
        (result['errors'] as List).any((error) => error is! String)) {
      throw const FormatException(
        'The accounting reconciliation response is invalid.',
      );
    }
    final count = (result['journalsCreated'] as num).toInt();
    final errors = (result['errors'] as List).cast<String>();
    return '${count == 0 ? 'No new journals' : '$count journal${count == 1 ? '' : 's'} created or posted.'}'
        '${errors.isEmpty ? '' : ' Reconciliation issues: ${errors.join(' ')}'}';
  }

  Future<void> _saveAccountingMappings() async {
    final missingPayment = _paymentMappingFields.any(
      (field) => _text(_accountingMapping, field.key) == null,
    );
    final missingMeal = _mealMappingFields.any(
      (field) => _text(_mealBookingMapping, field.key) == null,
    );
    if (missingPayment || missingMeal) {
      _showMessage(
        'Choose an account for every payment and meal-booking mapping.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    var mappingsSaved = false;
    try {
      await hospitalityApi.putJson(
        'payment-accounts/accounting-mapping',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          for (final field in _paymentMappingFields)
            field.key: _accountingMapping[field.key],
        },
      );
      await hospitalityApi.putJson(
        'payment-accounts/meal-booking-accounting-mapping',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          for (final field in _mealMappingFields)
            field.key: _mealBookingMapping[field.key],
        },
      );
      mappingsSaved = true;
      final result = await hospitalityApi.postJson(
        'payment-accounts/accounting/reconcile',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      final summary = _reconciliationMessage(result);
      await _load();
      if (mounted) _showMessage('Mappings saved. $summary');
    } catch (error) {
      if (mounted) {
        _showMessage(
          mappingsSaved
              ? 'Mappings saved, but accounting reconciliation failed: $error'
              : 'Could not save accounting mappings: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reconcileAccounting() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await hospitalityApi.postJson(
        'payment-accounts/accounting/reconcile',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      final summary = _reconciliationMessage(result);
      await _load();
      if (mounted) _showMessage(summary);
    } catch (error) {
      if (mounted) _showMessage('Could not reconcile accounting: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _accountingTab() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      const Text(
        'Use active tenant-wide chart accounts. Saving these mappings also reconciles completed payment journals.',
      ),
      const SizedBox(height: MobileSpacing.sectionTop),
      Text(
        'Payment accounting',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: MobileSpacing.xs),
      for (final field in _paymentMappingFields)
        _accountSelector(field, _accountingMapping),
      const SizedBox(height: MobileSpacing.xs),
      Text(
        'Meal bookings',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: MobileSpacing.xs),
      for (final field in _mealMappingFields)
        _accountSelector(field, _mealBookingMapping),
      const SizedBox(height: MobileSpacing.xs),
      Wrap(
        spacing: MobileSpacing.buttonVertical,
        runSpacing: MobileSpacing.xs,
        children: [
          FilledButton.icon(
            onPressed: _saving ? null : _saveAccountingMappings,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save and reconcile'),
          ),
          OutlinedButton.icon(
            onPressed: _saving ? null : _reconcileAccounting,
            icon: const Icon(Icons.sync),
            label: const Text('Reconcile journals'),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.accountManagement ? 'Payment accounts' : 'Payments'),
      bottom: TabBar(
        controller: _tabs,
        isScrollable: true,
        tabs: [
          Tab(text: 'Account'),
          Tab(text: 'Payments'),
          Tab(text: 'Transfers'),
          Tab(text: 'Payouts'),
          Tab(text: 'Settlements'),
          Tab(text: 'Beneficiaries'),
          Tab(text: 'Accounting'),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _PaymentError(message: _error!, onRetry: _load)
        : TabBarView(
            controller: _tabs,
            children: [
              _accountTab(),
              _paymentsTab(),
              _transfersTab(),
              _payoutsTab(),
              _settlementsTab(),
              _beneficiariesTab(),
              _accountingTab(),
            ],
          ),
    floatingActionButton: _PaymentActions(
      saving: _saving,
      selectedTab: _selectedTab,
      onTransfer: _transferFunds,
      onPayout: _initiatePayout,
    ),
  );

  Widget _accountTab() {
    final configured = _account?['configured'] == true;
    final account = _account?['account'];
    final accountMap = account is Map
        ? Map<String, dynamic>.from(account)
        : <String, dynamic>{};
    return ListView(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(MobileSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  configured
                      ? 'Payment account configured'
                      : 'Payment account not configured',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: enamel,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: MobileSpacing.buttonVertical),
                if (configured) ...[
                  _detailRow(
                    'Collection balance',
                    accountMap['collectionBalance'],
                  ),
                  _detailRow('Payout balance', accountMap['payoutBalance']),
                  _detailRow(
                    'Collection currency',
                    accountMap['collectionCurrency'],
                  ),
                  _detailRow('Payout currency', accountMap['payoutCurrency']),
                  _detailRow('Provider', accountMap['provider']),
                  if (_text(accountMap, 'payoutPartnerCode') != null)
                    _detailRow(
                      'Default settlement destination',
                      [
                            _text(accountMap, 'payoutPartnerCode'),
                            _text(accountMap, 'payoutAccountName'),
                            _text(accountMap, 'payoutAccountNumberMasked'),
                          ]
                          .whereType<String>()
                          .where((value) => value.isNotEmpty)
                          .join(' · '),
                    ),
                  _detailRow(
                    'Settlement mode',
                    accountMap['settlementMode'] ?? 'Not configured',
                  ),
                  _detailRow(
                    'Settlement approval',
                    accountMap['settlementAdminApproved'] == true
                        ? 'Approved'
                        : 'Pending',
                  ),
                  const SizedBox(height: MobileSpacing.sm),
                  FilledButton.icon(
                    onPressed: _saving ? null : _syncAccount,
                    icon: const Icon(Icons.sync),
                    label: const Text('Sync balances'),
                  ),
                ] else
                  Text(
                    _account?['message']?.toString() ??
                        'Configure a payment account before transfers or payouts.',
                    style: const TextStyle(color: MobilePalette.mutedText),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _detailRow(String label, dynamic value) => Padding(
    padding: const EdgeInsets.only(bottom: MobileSpacing.xxsPlus),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 2, child: Text(label)),
        const SizedBox(width: MobileSpacing.sm),
        Expanded(
          flex: 3,
          child: Text(
            value?.toString() ?? '-',
            textAlign: TextAlign.end,
            style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  Widget _paymentsTab() {
    if (_payments.isEmpty) return const _PaymentEmpty('No payment records.');
    return ListView(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      children: [
        for (final payment in _payments) ...[
          Card(
            child: ListTile(
              title: Text(
                '${_text(payment, 'currency') ?? ''} ${_text(payment, 'amount') ?? '0'}',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                '${_text(payment, 'status') ?? 'Unknown'} · '
                '${_text(payment, 'paymentMethod') ?? _text(payment, 'provider') ?? ''}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (payment['canManuallyConfirm'] == true)
                    IconButton(
                      tooltip: 'Confirm late success',
                      onPressed: _saving
                          ? null
                          : () => _confirmLatePayment(payment),
                      icon: const Icon(Icons.verified_outlined),
                    ),
                  IconButton(
                    tooltip: 'Refresh status',
                    onPressed: _saving ? null : () => _refreshPayment(payment),
                    icon: const Icon(Icons.sync),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
      ],
    );
  }

  Widget _transfersTab() {
    if (_transfers.isEmpty) {
      return const _PaymentEmpty('No internal transfers.');
    }
    return ListView(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      children: [
        for (final transfer in _transfers) ...[
          Card(
            child: ListTile(
              title: Text(
                '${_text(transfer, 'currency') ?? ''} ${_text(transfer, 'amount') ?? '0'}',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                '${_text(transfer, 'fromAccountType') ?? 'Collection'} → '
                '${_text(transfer, 'toAccountType') ?? 'Payout'} · '
                '${_text(transfer, 'status') ?? 'Unknown'}',
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
      ],
    );
  }

  Widget _payoutsTab() {
    if (_payouts.isEmpty) return const _PaymentEmpty('No payouts.');
    return ListView(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      children: [
        for (final payout in _payouts) ...[
          Card(
            child: ListTile(
              title: Text(
                '${_text(payout, 'currency') ?? ''} ${_text(payout, 'amount') ?? '0'}',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                [
                      _text(payout, 'status') ?? 'Unknown',
                      _text(payout, 'accountName'),
                      _text(payout, 'providerReference') ??
                          _text(payout, 'transactionId'),
                      _text(payout, 'failureReason'),
                    ]
                    .whereType<String>()
                    .where((value) => value.isNotEmpty)
                    .join(' · '),
              ),
              trailing: IconButton(
                tooltip: 'Refresh payout',
                onPressed: _saving ? null : () => _refreshPayout(payout),
                icon: const Icon(Icons.sync),
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
      ],
    );
  }

  Widget _settlementsTab() {
    if (_settlements.isEmpty) {
      return const _PaymentEmpty('No settlement records.');
    }
    return ListView(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      children: [
        for (final settlement in _settlements) ...[
          Card(
            child: ListTile(
              title: Text(
                '${_text(settlement, 'currency') ?? ''} ${_text(settlement, 'amount') ?? '0'}',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                [
                  'Status: ${_text(settlement, 'status') ?? 'Unknown'}',
                  'Payment: ${_text(settlement, 'paymentId') ?? '-'}',
                  if (_text(settlement, 'transferReference')
                      case final String ref)
                    'Transfer: $ref',
                  if (_text(settlement, 'payoutId') case final String payoutId)
                    'Payout: $payoutId',
                  if (_text(settlement, 'failureReason')
                      case final String reason)
                    'Issue: $reason',
                  if (_text(settlement, 'updatedAt') case final String updated)
                    'Updated: $updated',
                ].join('\n'),
              ),
              isThreeLine: true,
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
      ],
    );
  }
}

class _PaymentMappingField {
  const _PaymentMappingField(this.key, this.label, this.rules);

  final String key;
  final String label;
  final List<(String, String)> rules;

  bool accepts(Map<String, dynamic> account) => rules.any(
    (rule) =>
        _text(account, 'accountType') == rule.$1 &&
        _text(account, 'normalBalance') == rule.$2,
  );
}

class _PaymentActions extends StatelessWidget {
  const _PaymentActions({
    required this.saving,
    required this.selectedTab,
    required this.onTransfer,
    required this.onPayout,
  });

  final bool saving;
  final int selectedTab;
  final VoidCallback onTransfer;
  final VoidCallback onPayout;

  @override
  Widget build(BuildContext context) => switch (selectedTab) {
    0 => FloatingActionButton.extended(
      heroTag: 'transfer',
      onPressed: saving ? null : onTransfer,
      icon: const Icon(Icons.swap_horiz),
      label: const Text('Transfer funds'),
    ),
    3 => FloatingActionButton.extended(
      heroTag: 'payout',
      onPressed: saving ? null : onPayout,
      icon: const Icon(Icons.send_outlined),
      label: const Text('Initiate payout'),
    ),
    _ => const SizedBox.shrink(),
  };
}

class _PaymentEmpty extends StatelessWidget {
  const _PaymentEmpty(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.payments_outlined,
            size: MobileIconSize.emptyState,
            color: indigo,
          ),
          const SizedBox(height: MobileSpacing.xs),
          Text(message),
        ],
      ),
    ),
  );
}

class _PaymentError extends StatelessWidget {
  const _PaymentError({required this.message, required this.onRetry});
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
          OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}

String? _text(Map<String, dynamic> record, String key) =>
    record[key]?.toString();
