import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/idempotency_key.dart';
import '../data/inventory_stock_item.dart';
import '../data/procurement_requisition.dart';
import '../ui/mobile_theme.dart';

class ProcurementRequisitionsScreen extends StatefulWidget {
  const ProcurementRequisitionsScreen({
    super.key,
    required this.session,
    required this.venueId,
  });

  final MobileSession session;
  final String? venueId;

  @override
  State<ProcurementRequisitionsScreen> createState() =>
      _ProcurementRequisitionsScreenState();
}

class _ProcurementRequisitionsScreenState
    extends State<ProcurementRequisitionsScreen> {
  List<ProcurementRequisition> _requisitions = [];
  List<ProcurementApproval> _approvals = [];
  List<ProcurementCurrency> _currencies = [];
  List<InventoryStockItem> _inventory = [];
  final Map<String, String> _rejectionReasons = {};
  String _section = 'Requisitions';
  String? _currentUserId;
  String? _error;
  String? _busy;
  bool _canRequest = false;
  bool _canApprove = false;
  bool _loading = true;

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
      final identityResponse = await hospitalityApi.getJson(
        'auth/me',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (identityResponse is! Map) {
        throw const FormatException('The account response is invalid.');
      }
      final role = _stringValue(identityResponse, 'role');
      final currentUserId = _stringValue(identityResponse, 'id');
      final canApprove = role == 'Owner' || role == 'Manager';
      final results = await Future.wait<dynamic>([
        hospitalityApi.getRows(
          'suppliers/currencies',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'suppliers/requisitions',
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
        if (canApprove)
          hospitalityApi.getRows(
            'suppliers/approval-inbox',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
          ),
      ]);
      var index = 0;
      final currencies = (results[index++] as List<Map<String, dynamic>>)
          .map(ProcurementCurrency.fromJson)
          .toList();
      final requisitions = (results[index++] as List<Map<String, dynamic>>)
          .map(ProcurementRequisition.fromJson)
          .toList();
      final inventory = widget.venueId == null
          ? <InventoryStockItem>[]
          : (results[index++] as List<Map<String, dynamic>>)
                .map(InventoryStockItem.fromJson)
                .toList();
      final approvals = canApprove
          ? (results[index] as List<Map<String, dynamic>>)
                .map(ProcurementApproval.fromJson)
                .where(
                  (approval) =>
                      currentUserId == null ||
                      approval.requestedByUserId != currentUserId,
                )
                .toList()
          : <ProcurementApproval>[];
      if (!mounted) return;
      setState(() {
        _currentUserId = currentUserId;
        _canRequest = role == 'Owner' || role == 'Manager' || role == 'Staff';
        _canApprove = canApprove;
        _currencies = currencies;
        _requisitions = requisitions;
        _inventory = inventory;
        _approvals = approvals;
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

  Future<void> _createRequisition() async {
    if (!_canRequest || widget.venueId == null) return;
    final draft = await showModalBottomSheet<_RequisitionDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _RequisitionForm(currencies: _currencies, inventory: _inventory),
    );
    if (!mounted || draft == null) return;
    late final Map<String, dynamic> body;
    try {
      body = procurementRequisitionCreatePayload(
        venueId: widget.venueId!,
        currencyCode: draft.currencyCode,
        title: draft.title,
        notes: draft.notes,
        departmentCode: draft.departmentCode,
        costCenterCode: draft.costCenterCode,
        lines: draft.lines,
      );
    } on ArgumentError catch (error) {
      setState(() => _error = error.message.toString());
      return;
    }
    await _runAction('create', 'Requisition saved as a draft.', () async {
      await hospitalityApi.postJson(
        'suppliers/requisitions',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: body,
      );
    });
  }

  Future<void> _submitRequisition(ProcurementRequisition requisition) async {
    if (_busy != null || !requisition.canSubmit(actorId: _currentUserId)) {
      return;
    }
    if (!await _confirm(
      'Submit for approval?',
      'This submits “${requisition.title}” to the configured amount and role approval chain.',
      'Submit request',
    )) {
      return;
    }
    await _runAction(
      'submit-${requisition.id}',
      'Requisition submitted for approval.',
      () async {
        await hospitalityApi.postJson(
          'suppliers/requisitions/${requisition.id}/submit',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {'idempotencyKey': newIdempotencyKey()},
        );
      },
    );
  }

  Future<void> _decide(ProcurementApproval approval, String decision) async {
    if (_busy != null || !_canApprove) return;
    final reason = _rejectionReasons[approval.documentId]?.trim() ?? '';
    if (decision == 'Rejected' && reason.isEmpty) {
      setState(() => _error = 'Enter a reason before rejecting this request.');
      return;
    }
    final approved = decision == 'Approved';
    if (!await _confirm(
      approved ? 'Approve requisition?' : 'Reject requisition?',
      approved
          ? 'Approve “${approval.title}” for '
                '${approval.currencyCode} ${approval.estimatedTotal.toStringAsFixed(2)}?'
          : 'Reject “${approval.title}” with the reason provided?',
      approved ? 'Approve' : 'Reject',
    )) {
      return;
    }
    await _runAction(
      'decision-${approval.documentId}',
      approved ? 'Requisition approved.' : 'Requisition rejected.',
      () async {
        await hospitalityApi.postJson(
          'suppliers/requisitions/${approval.documentId}/decision',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {'decision': decision, 'reason': approved ? null : reason},
        );
      },
    );
  }

  Future<void> _runAction(
    String action,
    String successMessage,
    Future<void> Function() run,
  ) async {
    if (_busy != null) return;
    setState(() {
      _busy = action;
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
      if (mounted) setState(() => _busy = null);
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

  String _formatDate(DateTime value) =>
      MaterialLocalizations.of(context).formatMediumDate(value.toLocal());

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Procurement'),
      actions: [
        IconButton(
          tooltip: 'Refresh procurement',
          onPressed: _loading ? null : () => _load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: () => _load(showLoading: false),
      child: _loading
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: MobileLayout.panelHeight),
                Center(child: CircularProgressIndicator()),
              ],
            )
          : _buildContent(),
    ),
  );

  Widget _buildContent() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(
      MobileSpacing.sectionTop,
      MobileSpacing.sectionTop,
      MobileSpacing.sectionTop,
      MobileSpacing.xlPlus,
    ),
    children: [
      Text(
        _section,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: MobileSpacing.dense),
      Text(
        _section == 'Requisitions'
            ? 'Prepare inventory requests and send your drafts through the approval chain.'
            : 'Only the current eligible approval step can decide a request.',
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: MobilePalette.mutedText),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      if (_error != null) ...[
        _ProcurementNotice(message: _error!, isError: true),
        const SizedBox(height: MobileSpacing.buttonVertical),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => _load(),
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
          ),
        ),
      ],
      Wrap(
        spacing: MobileSpacing.xs,
        children: [
          ChoiceChip(
            label: Text('Requisitions (${_requisitions.length})'),
            selected: _section == 'Requisitions',
            onSelected: (_) => setState(() => _section = 'Requisitions'),
          ),
          ChoiceChip(
            label: Text('Approvals (${_approvals.length})'),
            selected: _section == 'Approvals',
            onSelected: _canApprove
                ? (_) => setState(() => _section = 'Approvals')
                : null,
          ),
        ],
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      if (_section == 'Requisitions') _buildRequisitions(),
      if (_section == 'Approvals') _buildApprovals(),
    ],
  );

  Widget _buildRequisitions() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (!_canRequest)
        const _ProcurementNotice(
          message: 'Your role cannot create procurement requisitions.',
        ),
      if (_canRequest && widget.venueId == null)
        const _ProcurementNotice(
          message:
              'Select a venue in the tenant workspace to create a requisition.',
        ),
      if (_canRequest && widget.venueId != null && _inventory.isEmpty)
        const _ProcurementNotice(
          message: 'Add inventory items to this venue before requesting them.',
        ),
      if (_canRequest && _currencies.isEmpty)
        const _ProcurementNotice(
          message: 'No supported currencies are available for requisitions.',
        ),
      if (_canRequest && widget.venueId != null)
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed:
                _busy == null && _inventory.isNotEmpty && _currencies.isNotEmpty
                ? _createRequisition
                : null,
            icon: const Icon(Icons.add),
            label: const Text('New requisition'),
          ),
        ),
      const SizedBox(height: MobileSpacing.buttonVertical),
      if (_requisitions.isEmpty)
        const _ProcurementNotice(
          message:
              'No requisitions found. Create a draft, then submit it for approval.',
        )
      else
        for (final requisition in _requisitions) ...[
          _requisitionCard(requisition),
          const SizedBox(height: MobileSpacing.xsPlus),
        ],
    ],
  );

  Widget _requisitionCard(ProcurementRequisition requisition) {
    final canSubmit = requisition.canSubmit(actorId: _currentUserId);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.fieldInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    requisition.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _RequisitionStatus(status: requisition.status),
              ],
            ),
            const SizedBox(height: MobileSpacing.compact),
            Text(
              '${requisition.estimatedTotal.toStringAsFixed(2)} ${requisition.currencyCode}',
              style: const TextStyle(
                color: MobilePalette.strongText,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: MobileSpacing.xxs),
            Text(
              [
                if (requisition.departmentCode?.isNotEmpty == true)
                  requisition.departmentCode!,
                if (requisition.costCenterCode?.isNotEmpty == true)
                  'Cost centre ${requisition.costCenterCode}',
                _formatDate(requisition.createdAt),
              ].join(' · '),
              style: const TextStyle(color: MobilePalette.mutedText),
            ),
            if (canSubmit) ...[
              const SizedBox(height: MobileSpacing.buttonVertical),
              OutlinedButton(
                onPressed: _busy == null
                    ? () => _submitRequisition(requisition)
                    : null,
                child: const Text('Submit for approval'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildApprovals() {
    if (!_canApprove) {
      return const _ProcurementNotice(
        message: 'The approval inbox is available to owners and managers.',
      );
    }
    if (_approvals.isEmpty) {
      return const _ProcurementNotice(
        message: 'No eligible procurement approvals are waiting.',
      );
    }
    return Column(
      children: [
        for (final approval in _approvals) ...[
          _approvalCard(approval),
          const SizedBox(height: MobileSpacing.xsPlus),
        ],
      ],
    );
  }

  Widget _approvalCard(ProcurementApproval approval) => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            approval.title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: enamel,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: MobileSpacing.xxsPlus),
          Text(
            'Step ${approval.approvalStep} · ${approval.approverRole}',
            style: const TextStyle(color: MobilePalette.mutedText),
          ),
          const SizedBox(height: MobileSpacing.tight),
          Text(
            '${approval.currencyCode} ${approval.estimatedTotal.toStringAsFixed(2)}'
            '${approval.departmentCode == null ? '' : ' · ${approval.departmentCode}'}',
            style: const TextStyle(
              color: MobilePalette.strongText,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: MobileSpacing.buttonVertical),
          TextField(
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Rejection reason',
              hintText: 'Required only to reject',
            ),
            onChanged: (value) =>
                _rejectionReasons[approval.documentId] = value,
          ),
          const SizedBox(height: MobileSpacing.buttonVertical),
          Wrap(
            spacing: MobileSpacing.xs,
            runSpacing: MobileSpacing.xs,
            children: [
              FilledButton.icon(
                onPressed: _busy == null
                    ? () => _decide(approval, 'Approved')
                    : null,
                icon: const Icon(Icons.check),
                label: const Text('Approve'),
              ),
              OutlinedButton.icon(
                onPressed: _busy == null
                    ? () => _decide(approval, 'Rejected')
                    : null,
                icon: const Icon(Icons.close),
                label: const Text('Reject'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _RequisitionDraft {
  const _RequisitionDraft({
    required this.currencyCode,
    required this.title,
    required this.notes,
    required this.departmentCode,
    required this.costCenterCode,
    required this.lines,
  });

  final String currencyCode;
  final String title;
  final String notes;
  final String departmentCode;
  final String costCenterCode;
  final List<ProcurementRequisitionLineDraft> lines;
}

class _RequisitionLineEditor {
  String? inventoryItemId;
  final description = TextEditingController();
  final quantity = TextEditingController();
  final unit = TextEditingController();
  final estimatedUnitCost = TextEditingController();
  final budgetCode = TextEditingController();
  final costCenterCode = TextEditingController();

  void dispose() {
    description.dispose();
    quantity.dispose();
    unit.dispose();
    estimatedUnitCost.dispose();
    budgetCode.dispose();
    costCenterCode.dispose();
  }
}

class _RequisitionForm extends StatefulWidget {
  const _RequisitionForm({required this.currencies, required this.inventory});

  final List<ProcurementCurrency> currencies;
  final List<InventoryStockItem> inventory;

  @override
  State<_RequisitionForm> createState() => _RequisitionFormState();
}

class _RequisitionFormState extends State<_RequisitionForm> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _notes = TextEditingController();
  final _departmentCode = TextEditingController();
  final _costCenterCode = TextEditingController();
  final _lines = <_RequisitionLineEditor>[_RequisitionLineEditor()];
  String? _currencyCode;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.currencies.length == 1) {
      _currencyCode = widget.currencies.single.code;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    _departmentCode.dispose();
    _costCenterCode.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  List<InventoryStockItem> _availableItems(_RequisitionLineEditor line) {
    final selectedElsewhere = _lines
        .where((item) => !identical(item, line))
        .map((item) => item.inventoryItemId)
        .whereType<String>()
        .toSet();
    return widget.inventory
        .where(
          (item) =>
              !selectedElsewhere.contains(item.id) ||
              item.id == line.inventoryItemId,
        )
        .toList();
  }

  String? _positiveQuantity(String? value) {
    final raw = value?.trim() ?? '';
    final quantity = double.tryParse(raw);
    if (quantity == null || !quantity.isFinite || quantity <= 0) {
      return 'Enter a positive quantity.';
    }
    if (!_atMostFourDecimals(raw)) return 'Use up to 4 decimal places.';
    return null;
  }

  String? _nonnegativeCost(String? value) {
    final raw = value?.trim() ?? '';
    final cost = double.tryParse(raw);
    if (cost == null || !cost.isFinite || cost < 0) {
      return 'Enter a nonnegative cost.';
    }
    if (!_atMostFourDecimals(raw)) return 'Use up to 4 decimal places.';
    return null;
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    if (_currencyCode == null || _currencyCode!.isEmpty) {
      setState(() => _error = 'Select a supported currency.');
      return;
    }
    if (_lines.any(
      (line) =>
          line.inventoryItemId == null || line.description.text.trim().isEmpty,
    )) {
      setState(
        () =>
            _error = 'Choose an inventory item and description for each line.',
      );
      return;
    }
    final itemIds = _lines.map((line) => line.inventoryItemId).toSet();
    if (itemIds.length != _lines.length) {
      setState(() => _error = 'Each inventory item can appear only once.');
      return;
    }
    Navigator.pop(
      context,
      _RequisitionDraft(
        currencyCode: _currencyCode!,
        title: _title.text,
        notes: _notes.text,
        departmentCode: _departmentCode.text,
        costCenterCode: _costCenterCode.text,
        lines: [
          for (final line in _lines)
            ProcurementRequisitionLineDraft(
              inventoryItemId: line.inventoryItemId!,
              description: line.description.text,
              quantity: double.parse(line.quantity.text),
              unit: line.unit.text,
              estimatedUnitCost: double.parse(line.estimatedUnitCost.text),
              budgetCode: line.budgetCode.text,
              costCenterCode: line.costCenterCode.text,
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
                'Create requisition',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: MobileSpacing.fieldInset),
              TextFormField(
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Requisition title',
                ),
                validator: (value) {
                  final title = value?.trim() ?? '';
                  if (title.isEmpty) return 'Enter a requisition title.';
                  if (title.length > 160) return 'Use 160 characters or fewer.';
                  return null;
                },
              ),
              const SizedBox(height: MobileSpacing.xs),
              DropdownButtonFormField<String>(
                initialValue: _currencyCode,
                decoration: const InputDecoration(labelText: 'Currency'),
                items: [
                  for (final currency in widget.currencies)
                    DropdownMenuItem(
                      value: currency.code,
                      child: Text('${currency.code} — ${currency.name}'),
                    ),
                ],
                onChanged: (value) => setState(() => _currencyCode = value),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                controller: _departmentCode,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Department'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                controller: _costCenterCode,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Cost centre'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                controller: _notes,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                ),
                validator: (value) => (value?.length ?? 0) > 2000
                    ? 'Use 2,000 characters or fewer.'
                    : null,
              ),
              const SizedBox(height: MobileSpacing.fieldInset),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Requested items',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _lines.length < widget.inventory.length
                        ? () => setState(
                            () => _lines.add(_RequisitionLineEditor()),
                          )
                        : null,
                    icon: const Icon(Icons.add, size: MobileIconSize.small),
                    label: const Text('Add line'),
                  ),
                ],
              ),
              for (var index = 0; index < _lines.length; index++)
                _lineForm(index, _lines[index]),
              if (_error != null) ...[
                const SizedBox(height: MobileSpacing.xs),
                _ProcurementNotice(message: _error!, isError: true),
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
                    onPressed: _save,
                    child: const Text('Save draft'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _lineForm(int index, _RequisitionLineEditor line) => Padding(
    padding: const EdgeInsets.only(bottom: MobileSpacing.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          initialValue: line.inventoryItemId,
          decoration: InputDecoration(labelText: 'Inventory item ${index + 1}'),
          items: [
            for (final item in _availableItems(line))
              DropdownMenuItem(
                value: item.id,
                child: Text(
                  item.unit.isEmpty ? item.name : '${item.name} (${item.unit})',
                ),
              ),
          ],
          onChanged: (value) {
            InventoryStockItem? item;
            for (final entry in widget.inventory) {
              if (entry.id == value) {
                item = entry;
                break;
              }
            }
            setState(() {
              line.inventoryItemId = value;
              if (item != null) {
                line.description.text = item.name;
                line.unit.text = item.unit;
              }
              _error = null;
            });
          },
        ),
        const SizedBox(height: MobileSpacing.xs),
        TextFormField(
          controller: line.description,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: 'Description ${index + 1}'),
          validator: (value) {
            final description = value?.trim() ?? '';
            if (description.isEmpty) return 'Enter an item description.';
            if (description.length > 250) return 'Use 250 characters or fewer.';
            return null;
          },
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
                validator: _positiveQuantity,
              ),
            ),
            const SizedBox(width: MobileSpacing.xs),
            Expanded(
              child: TextFormField(
                controller: line.unit,
                decoration: const InputDecoration(labelText: 'Unit'),
              ),
            ),
          ],
        ),
        const SizedBox(height: MobileSpacing.xs),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: line.estimatedUnitCost,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Estimated unit cost',
                ),
                validator: _nonnegativeCost,
              ),
            ),
            const SizedBox(width: MobileSpacing.xs),
            Expanded(
              child: TextFormField(
                controller: line.budgetCode,
                decoration: const InputDecoration(labelText: 'Budget code'),
                validator: (value) => (value?.trim().length ?? 0) > 80
                    ? 'Use 80 characters or fewer.'
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: MobileSpacing.xs),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: line.costCenterCode,
                decoration: const InputDecoration(
                  labelText: 'Line cost centre',
                ),
                validator: (value) => (value?.trim().length ?? 0) > 80
                    ? 'Use 80 characters or fewer.'
                    : null,
              ),
            ),
            if (_lines.length > 1)
              IconButton(
                tooltip: 'Remove requisition line',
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

class _RequisitionStatus extends StatelessWidget {
  const _RequisitionStatus({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (status.toLowerCase()) {
      'draft' => (MobilePalette.neutralSurface, MobilePalette.neutralText),
      'pendingapproval' => (
        MobilePalette.strongInfoSurface,
        MobilePalette.infoText,
      ),
      'approved' => (
        MobilePalette.successContainer,
        MobilePalette.strongSuccessText,
      ),
      'rejected' => (MobilePalette.errorContainer, MobilePalette.errorText),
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

class _ProcurementNotice extends StatelessWidget {
  const _ProcurementNotice({required this.message, this.isError = false});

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

bool _atMostFourDecimals(String value) =>
    !value.contains('.') || value.split('.').last.length <= 4;
