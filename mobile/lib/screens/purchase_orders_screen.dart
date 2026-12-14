import 'dart:convert';

import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/idempotency_key.dart';
import '../data/inventory_stock_item.dart';
import '../data/purchase_order.dart';
import '../data/supplier.dart';
import '../ui/mobile_theme.dart';

class PurchaseOrdersScreen extends StatefulWidget {
  const PurchaseOrdersScreen({
    super.key,
    required this.session,
    required this.venueId,
  });

  final MobileSession session;
  final String? venueId;

  @override
  State<PurchaseOrdersScreen> createState() => _PurchaseOrdersScreenState();
}

class _PurchaseOrdersScreenState extends State<PurchaseOrdersScreen> {
  List<PurchaseOrder> _orders = [];
  List<Supplier> _suppliers = [];
  List<InventoryStockItem> _inventory = [];
  String _statusFilter = 'All';
  String? _error;
  String? _busyAction;
  bool _canManage = false;
  bool _loading = true;
  final Map<String, Map<String, dynamic>> _pendingReceipts = {};
  final _receiptStorage = mobileStorage;

  static const _statuses = [
    'All',
    'Draft',
    'Submitted',
    'Received',
    'Cancelled',
  ];

  List<PurchaseOrder> get _filteredOrders => _statusFilter == 'All'
      ? _orders
      : _orders
            .where(
              (order) =>
                  order.status.toLowerCase() == _statusFilter.toLowerCase(),
            )
            .toList();

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  String get _pendingReceiptsKey =>
      'pending_supplier_receipts_${widget.session.tenant.toLowerCase()}';

  Future<void> _initialize() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _restorePendingReceipts();
      await _load(showLoading: false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not restore a pending goods receipt: $error';
        _loading = false;
      });
    }
  }

  Future<void> _restorePendingReceipts() async {
    final stored = await _receiptStorage.read(key: _pendingReceiptsKey);
    if (stored == null || stored.isEmpty) return;
    final decoded = jsonDecode(stored);
    if (decoded is! Map) {
      throw const FormatException('Saved receipt data is invalid.');
    }
    final restored = <String, Map<String, dynamic>>{};
    for (final entry in decoded.entries) {
      if (entry.key is! String || entry.value is! Map) {
        throw const FormatException('Saved receipt data is invalid.');
      }
      final body = <String, dynamic>{
        for (final field in (entry.value as Map).entries)
          field.key.toString(): field.value,
      };
      final key = body['idempotencyKey'];
      if (key is! String ||
          !RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
          ).hasMatch(key)) {
        throw const FormatException(
          'Saved receipt idempotency key is invalid.',
        );
      }
      restored[entry.key as String] = body;
    }
    if (mounted) {
      setState(() {
        _pendingReceipts
          ..clear()
          ..addAll(restored);
      });
    }
  }

  Future<void> _savePendingReceipt(
    String orderId,
    Map<String, dynamic> body,
  ) async {
    final updated = Map<String, Map<String, dynamic>>.from(_pendingReceipts)
      ..[orderId] = body;
    await _receiptStorage.write(
      key: _pendingReceiptsKey,
      value: jsonEncode(updated),
    );
    if (mounted) {
      setState(() {
        _pendingReceipts
          ..clear()
          ..addAll(updated);
      });
    }
  }

  Future<void> _clearPendingReceipt(String orderId) async {
    final updated = Map<String, Map<String, dynamic>>.from(_pendingReceipts)
      ..remove(orderId);
    await _receiptStorage.write(
      key: _pendingReceiptsKey,
      value: jsonEncode(updated),
    );
    if (mounted) {
      setState(() {
        _pendingReceipts
          ..clear()
          ..addAll(updated);
      });
    }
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
        hospitalityApi.getRows(
          'suppliers/purchase-orders?page=1&pageSize=100',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: widget.venueId == null
              ? const {}
              : {'venueId': widget.venueId!},
        ),
        if (widget.venueId != null)
          hospitalityApi.getRows(
            'inventory-items?page=1&pageSize=100',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
            query: {'venueId': widget.venueId!},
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
      final orders = (results[2] as List<Map<String, dynamic>>)
          .map(PurchaseOrder.fromJson)
          .toList();
      final inventory = widget.venueId == null
          ? <InventoryStockItem>[]
          : (results[3] as List<Map<String, dynamic>>)
                .map(InventoryStockItem.fromJson)
                .toList();
      if (!mounted) return;
      setState(() {
        _canManage = role == 'Owner' || role == 'Manager';
        _suppliers = suppliers;
        _orders = orders;
        _inventory = inventory;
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

  Future<void> _createOrder() async {
    if (!_canManage || widget.venueId == null) return;
    final draft = await showModalBottomSheet<_PurchaseOrderDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _PurchaseOrderForm(suppliers: _suppliers, inventory: _inventory),
    );
    if (!mounted || draft == null) return;

    final body = purchaseOrderCreatePayload(
      venueId: widget.venueId!,
      supplierId: draft.supplierId,
      expectedDeliveryDate: draft.expectedDeliveryDate,
      notes: draft.notes,
      lines: draft.lines,
    );
    await _runAction('create', 'Purchase order created as a draft.', () async {
      await hospitalityApi.postJson(
        'suppliers/purchase-orders',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: body,
      );
    });
  }

  Future<void> _submit(PurchaseOrder order) async {
    if (!order.canSubmit(canManage: _canManage)) return;
    if (!await _confirm(
      'Submit purchase order?',
      'This sends the draft into the supplier fulfillment workflow.',
      'Submit',
    )) {
      return;
    }
    await _runAction(
      'submit-${order.id}',
      'Purchase order submitted.',
      () async {
        await hospitalityApi.postJson(
          'suppliers/purchase-orders/${order.id}/submit',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: const {},
        );
      },
    );
  }

  Future<void> _cancel(PurchaseOrder order) async {
    if (!order.canCancel(canManage: _canManage)) return;
    if (!await _confirm(
      'Cancel purchase order?',
      'The order will no longer be eligible for receiving.',
      'Cancel order',
    )) {
      return;
    }
    await _runAction(
      'cancel-${order.id}',
      'Purchase order cancelled.',
      () async {
        await hospitalityApi.postJson(
          'suppliers/purchase-orders/${order.id}/cancel',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: const {},
        );
      },
    );
  }

  Future<void> _receive(PurchaseOrder order) async {
    if (_busyAction != null) return;
    final pendingBody = _pendingReceipts[order.id];
    if (pendingBody != null) {
      await _postReceipt(order, pendingBody);
      return;
    }
    if (!order.canReceive(canManage: _canManage)) {
      return;
    }

    final preparationAction = 'prepare-receipt-${order.id}';
    setState(() => _busyAction = preparationAction);
    try {
      final response = await hospitalityApi.getJson(
        'suppliers/purchase-orders/${order.id}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (response is! Map) {
        throw const FormatException(
          'The purchase-order detail response is invalid.',
        );
      }
      final detail = PurchaseOrder.fromJson(
        response.map((key, value) => MapEntry(key.toString(), value)),
      );
      if (detail.lines.isEmpty) {
        throw const FormatException(
          'This purchase order has no lines to receive.',
        );
      }
      if (!mounted) return;
      final receiptLines =
          await showModalBottomSheet<List<PurchaseReceiptLineDraft>>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => _GoodsReceiptForm(order: detail),
          );
      if (!mounted || receiptLines == null) return;

      final body = purchaseReceiptPayload(
        idempotencyKey: newIdempotencyKey(),
        receiptDate: DateTime.now().toUtc(),
        lines: receiptLines,
      );
      if (!await _confirm(
        'Record goods receipt?',
        'Accepted quantities update inventory and post the receipt to GRNI. '
            'Inventory, GRNI, and variance account mappings and tenant base '
            'currency must be configured first.',
        'Record receipt',
      )) {
        return;
      }
      if (!mounted) return;
      await _savePendingReceipt(order.id, body);
      if (!mounted) return;
      await _postReceipt(order, body);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted && _busyAction == preparationAction) {
        setState(() => _busyAction = null);
      }
    }
  }

  Future<void> _postReceipt(
    PurchaseOrder order,
    Map<String, dynamic> body,
  ) async {
    if (!mounted) return;
    setState(() {
      _busyAction = 'receipt-${order.id}';
      _error = null;
    });
    try {
      await hospitalityApi.postJson(
        'suppliers/purchase-orders/${order.id}/receipts',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: body,
      );
      if (!mounted) return;
      try {
        await _clearPendingReceipt(order.id);
      } catch (error) {
        setState(() {
          _error =
              'Receipt was accepted, but its saved retry record could '
              'not be cleared. Retry the same receipt: $error';
        });
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Receipt recorded. Stock and GRNI were updated.'),
        ),
      );
      await _load(showLoading: false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error =
              '${error.toString()} Retry this same receipt to avoid '
              'posting a duplicate.';
        });
      }
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _runAction(
    String action,
    String successMessage,
    Future<void> Function() run,
  ) async {
    setState(() {
      _busyAction = action;
      _error = null;
    });
    try {
      await run();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
      await _load(showLoading: false);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busyAction = null);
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
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  String _formatDate(DateTime date) => MaterialLocalizations.of(
    context,
  ).formatMediumDate(DateTime(date.year, date.month, date.day));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Purchase orders'),
      actions: [
        IconButton(
          tooltip: 'Refresh purchase orders',
          onPressed: _loading ? null : () => _load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: () => _load(showLoading: false),
      child: _buildBody(),
    ),
  );

  Widget _buildBody() {
    if (_loading) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: MobileLayout.panelHeight),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }
    if (_error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(MobileSpacing.sectionTop),
        children: [
          _PurchaseOrderNotice(message: _error!, isError: true),
          const SizedBox(height: MobileSpacing.buttonVertical),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _initialize,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ),
        ],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        MobileSpacing.sectionTop,
        MobileSpacing.sectionTop,
        MobileSpacing.sectionTop,
        MobileSpacing.xlPlus,
      ),
      children: [
        Text(
          'Purchase orders',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: enamel,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: MobileSpacing.dense),
        Text(
          'Create drafts, submit orders, and record received quantities.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: MobilePalette.mutedText),
        ),
        const SizedBox(height: MobileSpacing.fieldInset),
        if (!_canManage)
          const _PurchaseOrderNotice(
            message:
                'Only owners and managers can create, submit, cancel, or receive purchase orders.',
          ),
        if (_canManage && widget.venueId == null)
          const _PurchaseOrderNotice(
            message:
                'Select a venue in the tenant workspace to create purchase orders.',
          ),
        if (_canManage && widget.venueId != null && _suppliers.isEmpty)
          const _PurchaseOrderNotice(
            message: 'Add an active supplier before creating a purchase order.',
          ),
        if (_canManage && widget.venueId != null && _inventory.isEmpty)
          const _PurchaseOrderNotice(
            message:
                'Add inventory items to this venue before creating a purchase order.',
          ),
        if (_canManage && widget.venueId != null)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed:
                  _busyAction == null &&
                      _suppliers.isNotEmpty &&
                      _inventory.isNotEmpty
                  ? _createOrder
                  : null,
              icon: const Icon(Icons.add),
              label: const Text('New purchase order'),
            ),
          ),
        const SizedBox(height: MobileSpacing.buttonVertical),
        Wrap(
          spacing: MobileSpacing.xs,
          runSpacing: MobileSpacing.xs,
          children: [
            for (final status in _statuses)
              ChoiceChip(
                label: Text(status),
                selected: _statusFilter == status,
                onSelected: (_) => setState(() => _statusFilter = status),
              ),
          ],
        ),
        const SizedBox(height: MobileSpacing.fieldInset),
        if (_filteredOrders.isEmpty)
          _PurchaseOrderNotice(
            message: _orders.isEmpty
                ? 'No purchase orders found.'
                : 'No ${_statusFilter.toLowerCase()} purchase orders found.',
          )
        else
          for (final order in _filteredOrders) ...[
            _orderCard(order),
            const SizedBox(height: MobileSpacing.xsPlus),
          ],
      ],
    );
  }

  Widget _orderCard(PurchaseOrder order) {
    final isBusy = _busyAction != null;
    final pendingReceipt = _pendingReceipts[order.id];
    final canRetryReceipt = pendingReceipt != null;
    final canReceive =
        order.canReceive(canManage: _canManage) || canRetryReceipt;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.mdCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    order.supplierName,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _PurchaseOrderStatus(status: order.status),
              ],
            ),
            const SizedBox(height: MobileSpacing.compact),
            Text(
              '${order.totalCost.toStringAsFixed(2)} ${order.currencyCode}',
              style: const TextStyle(
                color: MobilePalette.strongText,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: MobileSpacing.xxs),
            Text(
              'Expected ${_formatDate(order.expectedDeliveryDate.toUtc())}',
              style: const TextStyle(color: MobilePalette.mutedText),
            ),
            if (order.receivedAt != null)
              Text(
                'Received ${_formatDate(order.receivedAt!.toLocal())}',
                style: const TextStyle(color: MobilePalette.mutedText),
              ),
            if (order.notes?.trim().isNotEmpty == true) ...[
              const SizedBox(height: MobileSpacing.xxsPlus),
              Text(
                order.notes!,
                style: const TextStyle(color: MobilePalette.mutedText),
              ),
            ],
            if (_canManage &&
                (order.canSubmit(canManage: true) ||
                    canReceive ||
                    order.canCancel(canManage: true))) ...[
              const SizedBox(height: MobileSpacing.sm),
              Wrap(
                spacing: MobileSpacing.xs,
                runSpacing: MobileSpacing.xs,
                children: [
                  if (order.canSubmit(canManage: true))
                    OutlinedButton(
                      onPressed: isBusy ? null : () => _submit(order),
                      child: const Text('Submit'),
                    ),
                  if (canReceive)
                    FilledButton.tonal(
                      onPressed: isBusy ? null : () => _receive(order),
                      child: Text(
                        canRetryReceipt ? 'Retry receipt' : 'Receive',
                      ),
                    ),
                  if (order.canCancel(canManage: true))
                    TextButton(
                      onPressed: isBusy ? null : () => _cancel(order),
                      child: const Text('Cancel order'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PurchaseOrderDraft {
  const _PurchaseOrderDraft({
    required this.supplierId,
    required this.expectedDeliveryDate,
    required this.notes,
    required this.lines,
  });

  final String supplierId;
  final DateTime expectedDeliveryDate;
  final String notes;
  final List<PurchaseOrderLineDraft> lines;
}

class _OrderLineEditor {
  String? inventoryItemId;
  final quantity = TextEditingController();
  final unitCost = TextEditingController();

  void dispose() {
    quantity.dispose();
    unitCost.dispose();
  }
}

class _PurchaseOrderForm extends StatefulWidget {
  const _PurchaseOrderForm({required this.suppliers, required this.inventory});

  final List<Supplier> suppliers;
  final List<InventoryStockItem> inventory;

  @override
  State<_PurchaseOrderForm> createState() => _PurchaseOrderFormState();
}

class _PurchaseOrderFormState extends State<_PurchaseOrderForm> {
  final _formKey = GlobalKey<FormState>();
  final _notes = TextEditingController();
  final _lines = <_OrderLineEditor>[_OrderLineEditor()];
  String? _supplierId;
  String? _error;
  DateTime _expectedDeliveryDate = DateTime.now();

  @override
  void dispose() {
    _notes.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseDeliveryDate() async {
    final today = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: _expectedDeliveryDate,
      firstDate: DateTime(today.year - 20),
      lastDate: DateTime(today.year + 20),
      helpText: 'Expected delivery date',
    );
    if (selected == null || !mounted) return;
    setState(
      () => _expectedDeliveryDate = DateTime(
        selected.year,
        selected.month,
        selected.day,
      ),
    );
  }

  String _formatDate(DateTime date) =>
      MaterialLocalizations.of(context).formatMediumDate(date);

  List<InventoryStockItem> _availableItems(_OrderLineEditor line) {
    final usedByOtherLines = _lines
        .where((other) => !identical(other, line))
        .map((other) => other.inventoryItemId)
        .whereType<String>()
        .toSet();
    return widget.inventory
        .where(
          (item) =>
              !usedByOtherLines.contains(item.id) ||
              item.id == line.inventoryItemId,
        )
        .toList();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    if (_supplierId == null) {
      setState(() => _error = 'Choose a supplier.');
      return;
    }
    if (_lines.any((line) => line.inventoryItemId == null)) {
      setState(() => _error = 'Choose an inventory item for every line.');
      return;
    }
    final ids = _lines.map((line) => line.inventoryItemId).toSet();
    if (ids.length != _lines.length) {
      setState(() => _error = 'Each inventory item can appear only once.');
      return;
    }

    Navigator.pop(
      context,
      _PurchaseOrderDraft(
        supplierId: _supplierId!,
        expectedDeliveryDate: _expectedDeliveryDate,
        notes: _notes.text,
        lines: [
          for (final line in _lines)
            PurchaseOrderLineDraft(
              inventoryItemId: line.inventoryItemId!,
              quantityOrdered: double.parse(line.quantity.text),
              unitCost: double.parse(line.unitCost.text),
            ),
        ],
      ),
    );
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
                'New purchase order',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: MobileSpacing.md),
              DropdownButtonFormField<String>(
                initialValue: _supplierId,
                decoration: const InputDecoration(labelText: 'Supplier'),
                items: [
                  for (final supplier in widget.suppliers)
                    DropdownMenuItem(
                      value: supplier.id,
                      child: Text(supplier.name),
                    ),
                ],
                onChanged: (value) => setState(() => _supplierId = value),
              ),
              const SizedBox(height: MobileSpacing.xs),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Expected delivery'),
                subtitle: Text(_formatDate(_expectedDeliveryDate)),
                trailing: const Icon(Icons.edit_calendar_outlined),
                onTap: _chooseDeliveryDate,
              ),
              TextFormField(
                controller: _notes,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                ),
              ),
              const SizedBox(height: MobileSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Line items',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _lines.length < widget.inventory.length
                        ? () => setState(() => _lines.add(_OrderLineEditor()))
                        : null,
                    icon: const Icon(Icons.add, size: MobileIconSize.small),
                    label: const Text('Add line'),
                  ),
                ],
              ),
              for (var index = 0; index < _lines.length; index++)
                _orderLine(index, _lines[index]),
              if (_error != null) ...[
                const SizedBox(height: MobileSpacing.xs),
                _PurchaseOrderNotice(message: _error!, isError: true),
              ],
              const SizedBox(height: MobileSpacing.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Dismiss'),
                  ),
                  const SizedBox(width: MobileSpacing.xs),
                  FilledButton(
                    onPressed: _save,
                    child: const Text('Create draft'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _orderLine(int index, _OrderLineEditor line) {
    final available = _availableItems(line);
    return Padding(
      padding: const EdgeInsets.only(bottom: MobileSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            initialValue: line.inventoryItemId,
            decoration: InputDecoration(
              labelText: 'Inventory item ${index + 1}',
            ),
            items: [
              for (final item in available)
                DropdownMenuItem(
                  value: item.id,
                  child: Text(
                    item.unit.isEmpty
                        ? item.name
                        : '${item.name} (${item.unit})',
                  ),
                ),
            ],
            onChanged: (value) => setState(() {
              line.inventoryItemId = value;
              _error = null;
            }),
          ),
          const SizedBox(height: MobileSpacing.xs),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: line.quantity,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Quantity'),
                  validator: (value) {
                    final number = double.tryParse(value ?? '');
                    if (number == null || !number.isFinite || number <= 0) {
                      return 'Enter a positive quantity.';
                    }
                    return null;
                  },
                ),
              ),
              const SizedBox(width: MobileSpacing.xs),
              Expanded(
                child: TextFormField(
                  controller: line.unitCost,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Unit cost'),
                  validator: (value) {
                    final number = double.tryParse(value ?? '');
                    if (number == null || !number.isFinite || number < 0) {
                      return 'Enter a nonnegative cost.';
                    }
                    return null;
                  },
                ),
              ),
              if (_lines.length > 1)
                IconButton(
                  tooltip: 'Remove line',
                  onPressed: () => setState(() {
                    _lines.removeAt(index).dispose();
                    _error = null;
                  }),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReceiptLineEditor {
  _ReceiptLineEditor(this.line)
    : received = TextEditingController(
        text: line.remaining == 0 ? '0' : _compactNumber(line.remaining),
      ),
      accepted = TextEditingController(
        text: line.remaining == 0 ? '0' : _compactNumber(line.remaining),
      );

  final PurchaseOrderLine line;
  final TextEditingController received;
  final TextEditingController accepted;
  final TextEditingController notes = TextEditingController();

  void dispose() {
    received.dispose();
    accepted.dispose();
    notes.dispose();
  }
}

class _GoodsReceiptForm extends StatefulWidget {
  const _GoodsReceiptForm({required this.order});

  final PurchaseOrder order;

  @override
  State<_GoodsReceiptForm> createState() => _GoodsReceiptFormState();
}

class _GoodsReceiptFormState extends State<_GoodsReceiptForm> {
  final _formKey = GlobalKey<FormState>();
  late final List<_ReceiptLineEditor> _lines;
  String? _error;

  @override
  void initState() {
    super.initState();
    _lines = widget.order.lines.map(_ReceiptLineEditor.new).toList();
  }

  @override
  void dispose() {
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  double? _number(String value) => double.tryParse(value.trim());

  bool _hasAtMostFourDecimals(String value) =>
      !value.contains('.') || value.split('.').last.length <= 4;

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    if (!_lines.any((line) => (_number(line.received.text) ?? 0) > 0)) {
      setState(
        () => _error = 'Receive a positive quantity for at least one item.',
      );
      return;
    }
    Navigator.pop(context, [
      for (final line in _lines)
        PurchaseReceiptLineDraft(
          purchaseOrderLineId: line.line.id,
          quantityReceived: _number(line.received.text) ?? 0,
          quantityAccepted: _number(line.accepted.text) ?? 0,
          rejectionNotes: line.notes.text,
        ),
    ]);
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
                'Receive · ${widget.order.supplierName}',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: MobileSpacing.xs),
              const Text(
                'Accepted quantities update stock and post to GRNI. Configure the '
                'inventory, GRNI, and variance account mappings and tenant base '
                'currency before receiving. Rejected quantities need a quality note.',
                style: TextStyle(
                  color: MobilePalette.mutedText,
                  height: MobileTypography.bodyLineHeight,
                ),
              ),
              const SizedBox(height: MobileSpacing.fieldInset),
              for (final line in _lines) ...[
                _receiptLine(line),
                const SizedBox(height: MobileSpacing.buttonVertical),
              ],
              if (_error != null) ...[
                const SizedBox(height: MobileSpacing.xxsPlus),
                _PurchaseOrderNotice(message: _error!, isError: true),
              ],
              const SizedBox(height: MobileSpacing.fieldInset),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Dismiss'),
                  ),
                  const SizedBox(width: MobileSpacing.xs),
                  FilledButton(
                    onPressed: _submit,
                    child: const Text('Review receipt'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _receiptLine(_ReceiptLineEditor line) {
    String? validateReceived(String? value) {
      final raw = value?.trim() ?? '';
      final quantity = _number(raw);
      if (quantity == null || !quantity.isFinite || quantity < 0) {
        return 'Enter a valid quantity.';
      }
      if (quantity > line.line.remaining) {
        return 'Maximum remaining is ${_compactNumber(line.line.remaining)}.';
      }
      if (!_hasAtMostFourDecimals(raw)) return 'Use up to 4 decimal places.';
      return null;
    }

    String? validateAccepted(String? value) {
      final raw = value?.trim() ?? '';
      final quantity = _number(raw);
      final received = _number(line.received.text);
      if (quantity == null || !quantity.isFinite || quantity < 0) {
        return 'Enter a valid quantity.';
      }
      if (received == null || quantity > received) {
        return 'Accepted cannot exceed received.';
      }
      if (!_hasAtMostFourDecimals(raw)) return 'Use up to 4 decimal places.';
      return null;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.smPlus),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              line.line.itemName,
              style: const TextStyle(
                color: enamel,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: MobileSpacing.tight),
            Text(
              'Ordered ${_compactNumber(line.line.quantityOrdered)} · '
              'received ${_compactNumber(line.line.quantityReceived)} · '
              'remaining ${_compactNumber(line.line.remaining)}',
              style: const TextStyle(
                color: MobilePalette.mutedText,
                fontSize: MobileTypography.bodySmall,
              ),
            ),
            const SizedBox(height: MobileSpacing.buttonVertical),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: line.received,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Received'),
                    validator: validateReceived,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: MobileSpacing.xs),
                Expanded(
                  child: TextFormField(
                    controller: line.accepted,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Accepted'),
                    validator: validateAccepted,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextFormField(
              controller: line.notes,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Quality / rejection note',
              ),
              validator: (_) {
                final received = _number(line.received.text);
                final accepted = _number(line.accepted.text);
                if (received != null &&
                    accepted != null &&
                    accepted < received &&
                    line.notes.text.trim().isEmpty) {
                  return 'Add a quality note for rejected quantity.';
                }
                return null;
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PurchaseOrderStatus extends StatelessWidget {
  const _PurchaseOrderStatus({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (status.toLowerCase()) {
      'draft' => (MobilePalette.neutralSurface, MobilePalette.neutralText),
      'submitted' => (MobilePalette.strongInfoSurface, MobilePalette.infoText),
      'received' => (
        MobilePalette.successContainer,
        MobilePalette.strongSuccessText,
      ),
      'cancelled' => (MobilePalette.errorContainer, MobilePalette.errorText),
      _ => (MobilePalette.neutralSurface, MobilePalette.neutralText),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(MobileRadius.dialog),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MobileSpacing.buttonVertical,
          vertical: MobileSpacing.dense,
        ),
        child: Text(
          status,
          style: TextStyle(
            color: foreground,
            fontSize: MobileTypography.bodySmall,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _PurchaseOrderNotice extends StatelessWidget {
  const _PurchaseOrderNotice({required this.message, this.isError = false});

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
          Icon(
            isError ? Icons.error_outline : Icons.info_outline,
            color: color,
            size: MobileIconSize.medium,
          ),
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

String _compactNumber(double value) =>
    value.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');
