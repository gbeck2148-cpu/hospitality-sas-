import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class WaitlistScreen extends StatefulWidget {
  const WaitlistScreen({super.key, required this.session, this.initialVenueId});

  final MobileSession session;
  final String? initialVenueId;

  @override
  State<WaitlistScreen> createState() => _WaitlistScreenState();
}

class _WaitlistScreenState extends State<WaitlistScreen> {
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _entries = [];
  List<Map<String, dynamic>> _tables = [];
  String? _venueId;
  bool _showAll = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _notice;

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
          _entries = [];
          _tables = [];
          _loading = false;
        });
        return;
      }
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'waitlist',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {
            'venueId': venueId,
            'activeOnly': (!_showAll).toString(),
            'page': '1',
            'pageSize': '100',
          },
        ),
        hospitalityApi.getJson(
          'dining-tables',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId, 'page': '1', 'pageSize': '100'},
        ),
      ]);
      final waitlistPage = responses[0];
      final tablePage = responses[1];
      if (waitlistPage is! Map ||
          waitlistPage['items'] is! List ||
          tablePage is! Map ||
          tablePage['items'] is! List) {
        throw const FormatException(
          'Waitlist or dining table data is invalid.',
        );
      }
      if (!mounted) return;
      setState(() {
        _venueId = venueId;
        _venues = venues;
        _entries = (waitlistPage['items'] as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _tables = (tablePage['items'] as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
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

  Future<void> _runAction(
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
      setState(() => _notice = successMessage);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _joinWaitlist() async {
    if (_venueId == null) return;
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final partyController = TextEditingController();
    final waitController = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add guest'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(labelText: 'Customer name'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextField(
                controller: phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Customer phone'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextField(
                controller: partyController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Party size'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextField(
                controller: waitController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Quoted wait (minutes)',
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
            onPressed: nameController.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, true),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (result != true || !mounted) {
      nameController.dispose();
      phoneController.dispose();
      partyController.dispose();
      waitController.dispose();
      return;
    }
    final name = nameController.text.trim();
    final phone = phoneController.text.trim();
    final partySize = int.tryParse(partyController.text.trim());
    final wait = int.tryParse(waitController.text.trim());
    nameController.dispose();
    phoneController.dispose();
    partyController.dispose();
    waitController.dispose();
    if (name.isEmpty || partySize == null || partySize < 1) {
      setState(() => _error = 'Enter a customer name and positive party size.');
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'waitlist',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': _venueId,
          'customerName': name,
          'customerPhone': phone.isEmpty ? null : phone,
          'partySize': partySize,
          'quotedWaitMinutes': wait,
        },
      ),
      'Guest added to the waitlist.',
    );
  }

  Future<void> _notifyEntry(Map<String, dynamic> entry) async {
    final id = _string(entry, 'id');
    if (id == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'waitlist/$id/notify',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      'Guest notified.',
    );
  }

  Future<void> _seatEntry(Map<String, dynamic> entry) async {
    final id = _string(entry, 'id');
    if (id == null) return;
    String? tableId;
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Seat guest'),
          content: DropdownButtonFormField<String>(
            initialValue: tableId,
            decoration: const InputDecoration(labelText: 'Dining table'),
            items: [
              for (final table in _tables)
                if (_string(table, 'id') case final String id)
                  DropdownMenuItem(
                    value: id,
                    child: Text(
                      '${_string(table, 'label') ?? 'Table'} · '
                      '${table['seatCapacity'] ?? 0} seats',
                    ),
                  ),
            ],
            onChanged: (value) => setDialogState(() => tableId = value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: tableId == null
                  ? null
                  : () => Navigator.pop(context, tableId),
              child: const Text('Seat'),
            ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'waitlist/$id/seat',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'diningTableId': selected},
      ),
      'Guest seated.',
    );
  }

  Future<void> _cancelEntry(Map<String, dynamic> entry) async {
    final id = _string(entry, 'id');
    if (id == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'waitlist/$id/cancel',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      'Waitlist entry cancelled.',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Waitlist'),
      actions: [
        IconButton(
          tooltip: 'Refresh waitlist',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _loading || _saving ? null : _joinWaitlist,
      icon: const Icon(Icons.person_add_alt),
      label: const Text('Add guest'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _WaitlistError(message: _error!, onRetry: _load)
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
                    setState(() => _venueId = value);
                    _load();
                  },
                ),
                const SizedBox(height: MobileSpacing.xs),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Show all statuses'),
                  value: _showAll,
                  onChanged: (value) {
                    setState(() => _showAll = value);
                    _load();
                  },
                ),
                if (_notice != null)
                  _WaitlistBanner(message: _notice!, error: false),
                const SizedBox(height: MobileSpacing.xs),
                if (_entries.isEmpty)
                  const _WaitlistEmpty(
                    title: 'No waitlist entries',
                    detail: 'Add a guest to begin the waitlist.',
                  )
                else
                  for (final entry in _entries) ...[
                    _waitlistCard(entry),
                    const SizedBox(height: MobileSpacing.xs),
                  ],
              ],
            ),
          ),
  );

  Widget _waitlistCard(Map<String, dynamic> entry) {
    final status = _string(entry, 'status') ?? 'Unknown';
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.people_outline, color: indigo),
        title: Text(
          _string(entry, 'customerName') ?? 'Guest',
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text('${entry['partySize'] ?? 0} guests · $status'),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          Text('Phone: ${_string(entry, 'customerPhone') ?? 'Not provided'}'),
          Text(
            'Quoted wait: ${entry['quotedWaitMinutes'] ?? 'Not set'} minutes',
          ),
          const SizedBox(height: MobileSpacing.xs),
          Wrap(
            spacing: MobileSpacing.xs,
            children: [
              if (status == 'Waiting')
                OutlinedButton(
                  onPressed: _saving ? null : () => _notifyEntry(entry),
                  child: const Text('Notify'),
                ),
              if (status == 'Waiting' || status == 'Notified')
                FilledButton(
                  onPressed: _saving ? null : () => _seatEntry(entry),
                  child: const Text('Seat'),
                ),
              if (status == 'Waiting' || status == 'Notified')
                TextButton(
                  onPressed: _saving ? null : () => _cancelEntry(entry),
                  child: const Text('Cancel'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WaitlistBanner extends StatelessWidget {
  const _WaitlistBanner({required this.message, required this.error});
  final String message;
  final bool error;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: MobileSpacing.buttonVertical),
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

class _WaitlistEmpty extends StatelessWidget {
  const _WaitlistEmpty({required this.title, required this.detail});
  final String title;
  final String detail;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.format_list_numbered,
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

class _WaitlistError extends StatelessWidget {
  const _WaitlistError({required this.message, required this.onRetry});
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
