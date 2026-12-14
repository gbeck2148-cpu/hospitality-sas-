import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class InventoryCountsScreen extends StatefulWidget {
  const InventoryCountsScreen({
    super.key,
    required this.session,
    this.initialVenueId,
  });

  final MobileSession session;
  final String? initialVenueId;

  @override
  State<InventoryCountsScreen> createState() => _InventoryCountsScreenState();
}

class _InventoryCountsScreenState extends State<InventoryCountsScreen> {
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _counts = [];
  Map<String, dynamic>? _selectedCount;
  String? _venueId;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _venueId = widget.initialVenueId;
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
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
      if (venueId != null &&
          !venues.any((venue) => _string(venue, 'id') == venueId)) {
        venueId = null;
      }
      venueId ??= venues.length == 1 ? _string(venues.single, 'id') : null;
      if (venueId == null) {
        setState(() {
          _venues = venues;
          _counts = [];
          _selectedCount = null;
          _loading = false;
        });
        return;
      }
      final counts = await hospitalityApi.getRows(
        'inventory-counts',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'venueId': venueId},
      );
      if (!mounted) return;
      setState(() {
        _venues = venues;
        _venueId = venueId;
        _counts = counts;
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

  Future<void> _startCount() async {
    if (_venueId == null || _saving) return;
    final notesController = TextEditingController();
    var blindCount = false;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Start inventory count'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: notesController,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Blind count'),
                value: blindCount,
                onChanged: (value) => setDialogState(() => blindCount = value),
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
              child: const Text('Start'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) {
      notesController.dispose();
      return;
    }
    final notes = notesController.text.trim();
    notesController.dispose();
    setState(() => _saving = true);
    try {
      final response = await hospitalityApi.postJson(
        'inventory-counts',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': _venueId,
          'notes': notes.isEmpty ? null : notes,
          'blindCount': blindCount,
        },
      );
      if (response is! Map || response['id'] is! String) {
        throw const FormatException(
          'The inventory count response did not include an ID.',
        );
      }
      await _load();
      await _openCount(response['id'] as String);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openCount(String id) async {
    setState(() => _loading = true);
    try {
      final response = await hospitalityApi.getJson(
        'inventory-counts/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (response is! Map) {
        throw const FormatException('The inventory count response is invalid.');
      }
      if (!mounted) return;
      setState(() {
        _selectedCount = Map<String, dynamic>.from(response);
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

  Future<void> _recordLine(Map<String, dynamic> line) async {
    final countId = _selectedCount == null
        ? null
        : _string(_selectedCount!, 'id');
    final itemId = _string(line, 'inventoryItemId');
    if (countId == null || itemId == null || _saving) return;
    final controller = TextEditingController(
      text: line['isCounted'] == true ? '${line['countedQuantity'] ?? ''}' : '',
    );
    final counted = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_string(line, 'name') ?? 'Inventory item'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Counted quantity'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: double.tryParse(controller.text.trim()) == null
                ? null
                : () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Record'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (counted == null) return;
    final quantity = double.tryParse(counted);
    if (quantity == null || quantity < 0) {
      setState(() => _error = 'Enter a nonnegative counted quantity.');
      return;
    }
    setState(() => _saving = true);
    try {
      await hospitalityApi.putJson(
        'inventory-counts/$countId/lines/$itemId',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'countedQuantity': quantity},
      );
      await _openCount(countId);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _completeCount() async {
    final countId = _selectedCount == null
        ? null
        : _string(_selectedCount!, 'id');
    if (countId == null) return;
    await _runSimple(
      () => hospitalityApi.postJson(
        'inventory-counts/$countId/complete',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      'Inventory count submitted for approval.',
    );
  }

  Future<void> _approveCount() async {
    final countId = _selectedCount == null
        ? null
        : _string(_selectedCount!, 'id');
    if (countId == null) return;
    await _runSimple(
      () => hospitalityApi.postJson(
        'inventory-counts/$countId/approve',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      'Inventory count approved.',
    );
  }

  Future<void> _runSimple(
    Future<dynamic> Function() action,
    String successMessage,
  ) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
      await _load();
      if (mounted) setState(() => _selectedCount = null);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Inventory counts'),
      actions: [
        IconButton(
          tooltip: 'Refresh counts',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _loading || _saving ? null : _startCount,
      icon: const Icon(Icons.add),
      label: const Text('Start count'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _CountError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _venueId,
                  decoration: const InputDecoration(labelText: 'Property'),
                  items: [
                    for (final venue in _venues)
                      if (_string(venue, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(_string(venue, 'name') ?? 'Property'),
                        ),
                  ],
                  onChanged: (value) {
                    setState(() {
                      _venueId = value;
                      _selectedCount = null;
                    });
                    _load();
                  },
                ),
                const SizedBox(height: MobileSpacing.sm),
                if (_selectedCount != null) _countDetail() else _countList(),
              ],
            ),
          ),
  );

  Widget _countList() {
    if (_counts.isEmpty) {
      return const _CountEmpty(
        title: 'No inventory counts',
        detail: 'Start a count to begin a stocktake.',
      );
    }
    return Column(
      children: [
        for (final count in _counts) ...[
          Card(
            child: ListTile(
              title: Text(
                '${_string(count, 'status') ?? 'Unknown'} count',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(_string(count, 'createdAt') ?? ''),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                final id = _string(count, 'id');
                if (id != null) _openCount(id);
              },
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
      ],
    );
  }

  Widget _countDetail() {
    final count = _selectedCount!;
    final rawLines = count['lines'];
    final lines = rawLines is List
        ? rawLines
              .whereType<Map>()
              .map((line) => Map<String, dynamic>.from(line))
              .toList()
        : <Map<String, dynamic>>[];
    final status = _string(count, 'status') ?? 'Unknown';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '$status inventory count',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _selectedCount = null),
              child: const Text('Back'),
            ),
          ],
        ),
        if (lines.isEmpty)
          const _CountEmpty(
            title: 'No count lines',
            detail: 'No inventory items were returned for this count.',
          )
        else
          for (final line in lines) ...[
            Card(
              child: ListTile(
                title: Text(
                  _string(line, 'name') ?? 'Inventory item',
                  style: const TextStyle(
                    color: enamel,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  'System ${line['systemQuantity'] ?? 'blind'} · '
                  'Counted ${line['isCounted'] == true ? line['countedQuantity'] : 'not recorded'}',
                ),
                trailing: status == 'InProgress'
                    ? TextButton(
                        onPressed: _saving ? null : () => _recordLine(line),
                        child: const Text('Record'),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: MobileSpacing.xs),
          ],
        if (status == 'InProgress')
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _saving ? null : _completeCount,
              child: const Text('Submit for approval'),
            ),
          ),
        if (status == 'PendingApproval')
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _saving ? null : _approveCount,
              child: const Text('Approve count'),
            ),
          ),
      ],
    );
  }
}

class _CountEmpty extends StatelessWidget {
  const _CountEmpty({required this.title, required this.detail});
  final String title;
  final String detail;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.fact_check_outlined,
          size: MobileIconSize.emptyState,
          color: indigo,
        ),
        const SizedBox(height: MobileSpacing.xs),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: MobileSpacing.xxs),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: const TextStyle(color: MobilePalette.mutedText),
        ),
      ],
    ),
  );
}

class _CountError extends StatelessWidget {
  const _CountError({required this.message, required this.onRetry});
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
