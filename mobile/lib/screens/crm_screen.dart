import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class CrmScreen extends StatefulWidget {
  const CrmScreen({
    super.key,
    required this.session,
    this.venueId,
    this.initialTab = 0,
  });

  final MobileSession session;
  final String? venueId;
  final int initialTab;

  @override
  State<CrmScreen> createState() => _CrmScreenState();
}

class _CrmScreenState extends State<CrmScreen> {
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _customers = [];
  List<Map<String, dynamic>> _campaigns = [];
  List<Map<String, dynamic>> _giftCards = [];
  List<Map<String, dynamic>> _loyaltyPrograms = [];
  List<Map<String, dynamic>> _promotions = [];
  String? _venueId;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _venueId = widget.venueId;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final venues = await hospitalityApi.getRows(
        'venues',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      String? venueId = _venueId;
      if (venueId == null ||
          !venues.any((venue) => _text(venue, 'id') == venueId)) {
        venueId = venues.length == 1 ? _text(venues.single, 'id') : null;
      }
      if (venueId == null) {
        setState(() {
          _venues = venues;
          _loading = false;
        });
        return;
      }
      final customers = await hospitalityApi.getRows(
        'customers',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: const {'page': '1', 'pageSize': '50'},
      );
      final campaigns = await hospitalityApi.getRows(
        'customer-communications/campaigns',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      final giftCards = await hospitalityApi.getRows(
        'gift-cards',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'venueId': venueId, 'page': '1', 'pageSize': '50'},
      );
      final loyalty = await hospitalityApi.getRows(
        'loyalty/programs',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'venueId': venueId},
      );
      final promotions = await hospitalityApi.getRows(
        'promotions',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'venueId': venueId},
      );
      if (!mounted) return;
      setState(() {
        _venues = venues;
        _venueId = venueId;
        _customers = customers;
        _campaigns = campaigns;
        _giftCards = giftCards;
        _loyaltyPrograms = loyalty;
        _promotions = promotions;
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

  Future<void> _run(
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
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _createCustomer() async {
    final first = TextEditingController();
    final last = TextEditingController();
    final email = TextEditingController();
    final phone = TextEditingController();
    final tags = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add customer'),
        content: SingleChildScrollView(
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
              TextField(
                controller: tags,
                decoration: const InputDecoration(
                  labelText: 'Tags (comma separated)',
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
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    final firstName = first.text.trim();
    final lastName = last.text.trim();
    final emailValue = email.text.trim();
    final phoneValue = phone.text.trim();
    final tagsValue = tags.text.trim();
    for (final controller in [first, last, email, phone, tags]) {
      controller.dispose();
    }
    if (confirmed != true || firstName.isEmpty || lastName.isEmpty) return;
    await _run(
      () => hospitalityApi.postJson(
        'customers',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'firstName': firstName,
          'lastName': lastName,
          'email': emailValue.isEmpty ? null : emailValue,
          'phone': phoneValue.isEmpty ? null : phoneValue,
          'tags': tagsValue.isEmpty ? null : tagsValue,
        },
      ),
      'Customer added.',
    );
  }

  Future<void> _createCampaign() async {
    final name = TextEditingController();
    final subject = TextEditingController();
    final body = TextEditingController();
    String? channel;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create campaign'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: channel,
                  decoration: const InputDecoration(labelText: 'Channel'),
                  items: const [
                    DropdownMenuItem(value: 'email', child: Text('Email')),
                    DropdownMenuItem(value: 'sms', child: Text('SMS')),
                  ],
                  onChanged: (value) => setDialogState(() => channel = value),
                ),
                TextField(
                  controller: subject,
                  decoration: const InputDecoration(labelText: 'Subject'),
                ),
                TextField(
                  controller: body,
                  maxLines: 4,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(labelText: 'Message'),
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
                  name.text.trim().isEmpty ||
                      body.text.trim().isEmpty ||
                      channel == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Queue'),
            ),
          ],
        ),
      ),
    );
    final nameValue = name.text.trim();
    final subjectValue = subject.text.trim();
    final bodyValue = body.text.trim();
    for (final controller in [name, subject, body]) {
      controller.dispose();
    }
    final selectedChannel = channel;
    if (confirmed != true ||
        nameValue.isEmpty ||
        bodyValue.isEmpty ||
        selectedChannel == null) {
      return;
    }
    await _run(
      () => hospitalityApi.postJson(
        'customer-communications/campaigns',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'name': nameValue,
          'channel': selectedChannel,
          'subject': subjectValue.isEmpty ? null : subjectValue,
          'body': bodyValue,
        },
      ),
      'Campaign queued.',
    );
  }

  Future<void> _createGiftCard() async {
    if (_venueId == null) return;
    final amount = TextEditingController();
    final purchaser = TextEditingController();
    final recipient = TextEditingController();
    String? paymentMethod;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Issue gift card'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setDialogState(() {}),
                decoration: const InputDecoration(labelText: 'Amount'),
              ),
              TextField(
                controller: purchaser,
                decoration: const InputDecoration(labelText: 'Purchaser name'),
              ),
              TextField(
                controller: recipient,
                decoration: const InputDecoration(labelText: 'Recipient name'),
              ),
              DropdownButtonFormField<String>(
                initialValue: paymentMethod,
                decoration: const InputDecoration(
                  labelText: 'Payment received by',
                ),
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(
                    value: 'bank_transfer',
                    child: Text('Verified bank transfer'),
                  ),
                ],
                onChanged: (value) =>
                    setDialogState(() => paymentMethod = value),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed:
                  double.tryParse(amount.text.trim()) == null ||
                      paymentMethod == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Issue'),
            ),
          ],
        ),
      ),
    );
    final value = double.tryParse(amount.text.trim());
    final purchaserValue = purchaser.text.trim();
    final recipientValue = recipient.text.trim();
    amount.dispose();
    purchaser.dispose();
    recipient.dispose();
    if (confirmed != true) return;
    if (value == null || !value.isFinite || value <= 0) {
      setState(() => _error = 'Enter a positive gift-card amount.');
      return;
    }
    if (paymentMethod == null) {
      setState(() => _error = 'Choose how the gift-card payment was received.');
      return;
    }
    await _run(
      () => hospitalityApi.postJson(
        'gift-cards',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': _venueId,
          'amount': value,
          'purchaserName': purchaserValue.isEmpty ? null : purchaserValue,
          'recipientName': recipientValue.isEmpty ? null : recipientValue,
          'paymentMethod': paymentMethod,
        },
      ),
      'Gift card issued.',
    );
  }

  Future<void> _createPromotion() async {
    if (_venueId == null) return;
    final code = TextEditingController();
    final description = TextEditingController();
    final discount = TextEditingController();
    String? discountType;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create promotion'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: code,
                decoration: const InputDecoration(labelText: 'Code'),
              ),
              DropdownButtonFormField<String>(
                initialValue: discountType,
                decoration: const InputDecoration(labelText: 'Discount type'),
                items: const [
                  DropdownMenuItem(value: 'Percent', child: Text('Percent')),
                  DropdownMenuItem(value: 'Fixed', child: Text('Fixed amount')),
                ],
                onChanged: (value) =>
                    setDialogState(() => discountType = value),
              ),
              TextField(
                controller: discount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Discount value'),
              ),
              TextField(
                controller: description,
                decoration: const InputDecoration(labelText: 'Description'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: discountType == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    final codeValue = code.text.trim();
    final descriptionValue = description.text.trim();
    final discountValue = double.tryParse(discount.text.trim());
    code.dispose();
    description.dispose();
    discount.dispose();
    final selectedDiscountType = discountType;
    if (confirmed != true ||
        codeValue.isEmpty ||
        discountValue == null ||
        discountValue <= 0 ||
        selectedDiscountType == null) {
      return;
    }
    await _run(
      () => hospitalityApi.postJson(
        'promotions',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': _venueId,
          'code': codeValue,
          'description': descriptionValue.isEmpty ? null : descriptionValue,
          'discountType': selectedDiscountType,
          'discountValue': discountValue,
        },
      ),
      'Promotion created.',
    );
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    initialIndex: widget.initialTab.clamp(0, 4),
    length: 5,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Customer & Loyalty'),
        bottom: const TabBar(
          isScrollable: true,
          tabs: [
            Tab(text: 'Customers'),
            Tab(text: 'Communications'),
            Tab(text: 'Gift cards'),
            Tab(text: 'Loyalty'),
            Tab(text: 'Promotions'),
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
          ? _CrmError(message: _error!, onRetry: _load)
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MobileSpacing.fieldInset,
                    MobileSpacing.sm,
                    MobileSpacing.fieldInset,
                    0,
                  ),
                  child: DropdownButtonFormField<String>(
                    initialValue: _venueId,
                    decoration: const InputDecoration(labelText: 'Property'),
                    items: [
                      for (final venue in _venues)
                        DropdownMenuItem(
                          value: _text(venue, 'id'),
                          child: Text(_text(venue, 'name') ?? 'Property'),
                        ),
                    ],
                    onChanged: (value) {
                      setState(() => _venueId = value);
                      _load();
                    },
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _customersTab(),
                      _communicationsTab(),
                      _giftCardsTab(),
                      _loyaltyTab(),
                      _promotionsTab(),
                    ],
                  ),
                ),
              ],
            ),
    ),
  );

  Widget _customersTab() => _customerList(
    _customers,
    empty: 'No customers.',
    onAdd: _saving ? null : _createCustomer,
  );

  Widget _communicationsTab() => _customerList(
    _campaigns,
    empty: 'No campaigns.',
    onAdd: _saving ? null : _createCampaign,
  );

  Widget _giftCardsTab() => _customerList(
    _giftCards,
    empty: 'No gift cards.',
    onAdd: _saving ? null : _createGiftCard,
  );

  Widget _loyaltyTab() =>
      _customerList(_loyaltyPrograms, empty: 'No loyalty programs.');

  Widget _promotionsTab() => _customerList(
    _promotions,
    empty: 'No promotions.',
    onAdd: _saving ? null : _createPromotion,
  );

  Widget _customerList(
    List<Map<String, dynamic>> records, {
    required String empty,
    VoidCallback? onAdd,
  }) => Stack(
    children: [
      if (records.isEmpty)
        Center(child: Text(empty))
      else
        ListView(
          padding: const EdgeInsets.all(MobileSpacing.fieldInset),
          children: [
            for (final record in records) ...[
              Card(
                child: ListTile(
                  title: Text(
                    _recordTitle(record),
                    style: const TextStyle(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(_recordSubtitle(record)),
                ),
              ),
              const SizedBox(height: MobileSpacing.xs),
            ],
          ],
        ),
      if (onAdd != null)
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton(
            onPressed: onAdd,
            child: const Icon(Icons.add),
          ),
        ),
    ],
  );

  String _recordTitle(Map<String, dynamic> record) =>
      _text(record, 'name') ??
      (_text(record, 'firstName') != null
          ? '${_text(record, 'firstName')} ${_text(record, 'lastName') ?? ''}'
          : _text(record, 'code') ??
                _text(record, 'title') ??
                _text(record, 'recipientName') ??
                'Record');

  String _recordSubtitle(Map<String, dynamic> record) {
    final status = _text(record, 'status');
    final email = _text(record, 'email');
    final phone = _text(record, 'phone');
    final points = record['pointsBalance'];
    final balance = record['currentBalance'];
    final discount = record['discountValue'];
    return [
      ?status,
      ?email,
      ?phone,
      ?(points == null ? null : 'Points: $points'),
      ?(balance == null ? null : 'Balance: $balance'),
      ?(discount == null
          ? null
          : '$discount${_text(record, 'discountType') == 'Percent' ? '%' : ''}'),
    ].join(' · ');
  }
}

class _CrmError extends StatelessWidget {
  const _CrmError({required this.message, required this.onRetry});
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
