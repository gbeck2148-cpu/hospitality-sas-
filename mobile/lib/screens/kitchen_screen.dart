import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';

class KitchenScreen extends StatefulWidget {
  const KitchenScreen({super.key, required this.session, this.initialVenueId});

  final MobileSession session;
  final String? initialVenueId;

  @override
  State<KitchenScreen> createState() => _KitchenScreenState();
}

class _KitchenScreenState extends State<KitchenScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _stations = [];
  List<Map<String, dynamic>> _tickets = [];
  List<Map<String, dynamic>> _manualTickets = [];
  List<Map<String, dynamic>> _teamMessages = [];
  String? _venueId;
  String _stationFilter = 'All';
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _venueId = widget.initialVenueId;
    _tabs = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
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
      venueId ??= venues.isEmpty ? null : _string(venues.first, 'id');
      if (venueId == null) {
        setState(() {
          _venues = venues;
          _stations = [];
          _tickets = [];
          _manualTickets = [];
          _teamMessages = [];
          _loading = false;
        });
        return;
      }
      final ticketQuery = <String, String>{
        'venueId': venueId,
        'activeOnly': 'true',
        if (_stationFilter != 'All' && _stationFilter != 'Unrouted')
          'stationId': _stationFilter,
        if (_stationFilter == 'Unrouted') 'unroutedOnly': 'true',
      };
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getRows(
          'kitchen/stations',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId},
        ),
        hospitalityApi.getRows(
          'kitchen/tickets',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: ticketQuery,
        ),
        hospitalityApi.getRows(
          'kitchen/manual-tickets',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId, 'activeOnly': 'true'},
        ),
        hospitalityApi.getRows(
          'kitchen/team-messages',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId},
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _venueId = venueId;
        _venues = venues;
        _stations = responses[0] as List<Map<String, dynamic>>;
        _tickets = responses[1] as List<Map<String, dynamic>>;
        _manualTickets = responses[2] as List<Map<String, dynamic>>;
        _teamMessages = responses[3] as List<Map<String, dynamic>>;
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

  Future<void> _updateTicketStatus(
    Map<String, dynamic> ticket,
    String status,
  ) async {
    final id = _string(ticket, 'id');
    if (id == null || _saving) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'kitchen/tickets/$id/status',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'newStatus': status},
      ),
      status == 'Bumped'
          ? 'Ticket bumped.'
          : status == 'Ready'
          ? 'Ticket marked ready.'
          : 'Ticket started.',
    );
  }

  Future<void> _voidTicket(Map<String, dynamic> ticket) async {
    final id = _string(ticket, 'id');
    if (id == null) return;
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Void kitchen ticket'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Reason',
            alignLabelWithHint: true,
          ),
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
            child: const Text('Void'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'kitchen/tickets/$id/void',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'reason': reason},
      ),
      'Ticket voided.',
    );
  }

  Future<void> _createManualTicket() async {
    if (_venueId == null) return;
    final titleController = TextEditingController();
    final instructionsController = TextEditingController();
    final quantityController = TextEditingController(text: '1');
    String? stationId;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create manual ticket'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: quantityController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: stationId,
                  decoration: const InputDecoration(labelText: 'Station'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Unrouted'),
                    ),
                    for (final station in _stations)
                      if (_string(station, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(_string(station, 'name') ?? 'Station'),
                        ),
                  ],
                  onChanged: (value) => setDialogState(() => stationId = value),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: instructionsController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Instructions',
                    alignLabelWithHint: true,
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
              onPressed: titleController.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) {
      titleController.dispose();
      instructionsController.dispose();
      quantityController.dispose();
      return;
    }
    final title = titleController.text.trim();
    final instructions = instructionsController.text.trim();
    final quantity = int.tryParse(quantityController.text.trim()) ?? 0;
    titleController.dispose();
    instructionsController.dispose();
    quantityController.dispose();
    await _runAction(
      () => hospitalityApi.postJson(
        'kitchen/manual-tickets',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': _venueId,
          'stationId': stationId,
          'menuItemId': null,
          'title': title,
          'quantity': quantity,
          'instructions': instructions.isEmpty ? null : instructions,
          'dueAt': null,
        },
      ),
      'Manual ticket created.',
    );
  }

  Future<void> _updateManualTicketStatus(Map<String, dynamic> ticket) async {
    final id = _string(ticket, 'id');
    if (id == null) return;
    var status = _string(ticket, 'status') ?? 'New';
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Change manual ticket status'),
          content: DropdownButtonFormField<String>(
            initialValue: status,
            decoration: const InputDecoration(labelText: 'Status'),
            items: const [
              DropdownMenuItem(value: 'New', child: Text('New')),
              DropdownMenuItem(value: 'InProgress', child: Text('In progress')),
              DropdownMenuItem(value: 'Ready', child: Text('Ready')),
              DropdownMenuItem(value: 'Bumped', child: Text('Bumped')),
              DropdownMenuItem(value: 'Voided', child: Text('Voided')),
            ],
            onChanged: (value) =>
                setDialogState(() => status = value ?? status),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, status),
              child: const Text('Update'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'kitchen/manual-tickets/$id/status',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'newStatus': result, 'reason': null},
      ),
      'Manual ticket updated.',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Kitchen'),
      actions: [
        IconButton(
          tooltip: 'Refresh kitchen',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
      bottom: TabBar(
        controller: _tabs,
        tabs: const [
          Tab(text: 'Tickets'),
          Tab(text: 'Manual'),
          Tab(text: 'Messages'),
        ],
      ),
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _loading || _saving ? null : _createManualTicket,
      icon: const Icon(Icons.add),
      label: const Text('Manual ticket'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _KitchenError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                  child: Column(
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: _venueId,
                        decoration: const InputDecoration(
                          labelText: 'Property',
                        ),
                        items: [
                          for (final venue in _venues)
                            if (_string(venue, 'id') case final String id)
                              DropdownMenuItem(
                                value: id,
                                child: Text(
                                  _string(venue, 'name') ?? 'Property',
                                ),
                              ),
                        ],
                        onChanged: (value) {
                          setState(() => _venueId = value);
                          _load();
                        },
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: _stationFilter,
                        decoration: const InputDecoration(labelText: 'Station'),
                        items: [
                          const DropdownMenuItem(
                            value: 'All',
                            child: Text('All stations'),
                          ),
                          const DropdownMenuItem(
                            value: 'Unrouted',
                            child: Text('Unrouted'),
                          ),
                          for (final station in _stations)
                            if (_string(station, 'id') case final String id)
                              DropdownMenuItem(
                                value: id,
                                child: Text(
                                  _string(station, 'name') ?? 'Station',
                                ),
                              ),
                        ],
                        onChanged: (value) {
                          setState(() => _stationFilter = value ?? 'All');
                          _load();
                        },
                      ),
                    ],
                  ),
                ),
                if (_notice != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                    child: _KitchenBanner(message: _notice!, error: false),
                  ),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [
                      _buildTickets(),
                      _buildManualTickets(),
                      _buildMessages(),
                    ],
                  ),
                ),
              ],
            ),
          ),
  );

  Widget _buildTickets() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(14),
    children: [
      if (_tickets.isEmpty)
        const _KitchenEmpty(
          title: 'No active tickets',
          detail: 'Tickets appear as orders enter kitchen production.',
        )
      else
        for (final ticket in _tickets) ...[
          _ticketCard(ticket),
          const SizedBox(height: 8),
        ],
    ],
  );

  Widget _ticketCard(Map<String, dynamic> ticket) {
    final status = _string(ticket, 'status') ?? 'Unknown';
    return Card(
      child: ExpansionTile(
        leading: Icon(
          status == 'Bumped'
              ? Icons.check_circle_outline
              : Icons.soup_kitchen_outlined,
          color: status == 'Bumped' ? teal : indigo,
        ),
        title: Text(
          _string(ticket, 'orderNumber') == null
              ? 'Kitchen ticket'
              : 'Order ${_string(ticket, 'orderNumber')}',
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '$status · ${_string(ticket, 'stationName') ?? 'Unrouted'}',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        children: [
          if (ticket['lines'] is List)
            for (final rawLine in ticket['lines'] as List)
              if (rawLine is Map)
                Text(
                  '${rawLine['quantity'] ?? 0} × ${rawLine['menuItemName'] ?? 'Menu item'}',
                ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              if (status == 'New')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _updateTicketStatus(ticket, 'InProgress'),
                  child: const Text('Start'),
                ),
              if (status == 'InProgress')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _updateTicketStatus(ticket, 'Ready'),
                  child: const Text('Mark ready'),
                ),
              if (status == 'Ready')
                FilledButton(
                  onPressed: _saving
                      ? null
                      : () => _updateTicketStatus(ticket, 'Bumped'),
                  child: const Text('Bump'),
                ),
              TextButton(
                onPressed: _saving ? null : () => _voidTicket(ticket),
                child: const Text('Void'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildManualTickets() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(14),
    children: [
      if (_manualTickets.isEmpty)
        const _KitchenEmpty(
          title: 'No manual tickets',
          detail:
              'Create a ticket for prep or a menu-independent kitchen task.',
        )
      else
        for (final ticket in _manualTickets) ...[
          Card(
            child: ListTile(
              leading: const Icon(Icons.assignment_outlined, color: indigo),
              title: Text(
                _string(ticket, 'title') ?? 'Manual ticket',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${ticket['quantity'] ?? 0} · '
                '${_string(ticket, 'status') ?? 'Unknown'}',
              ),
              trailing: IconButton(
                tooltip: 'Change manual ticket status',
                onPressed: _saving
                    ? null
                    : () => _updateManualTicketStatus(ticket),
                icon: const Icon(Icons.tune_outlined),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
    ],
  );

  Widget _buildMessages() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(14),
    children: [
      if (_teamMessages.isEmpty)
        const _KitchenEmpty(
          title: 'No team messages',
          detail: 'Kitchen team messages will appear here.',
        )
      else
        for (final message in _teamMessages) ...[
          Card(
            child: ListTile(
              title: Text(_string(message, 'authorName') ?? 'Team member'),
              subtitle: Text(_string(message, 'message') ?? ''),
            ),
          ),
          const SizedBox(height: 8),
        ],
    ],
  );
}

class _KitchenBanner extends StatelessWidget {
  const _KitchenBanner({required this.message, required this.error});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: error ? const Color(0xFFFFF1F0) : const Color(0xFFEAF7F3),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: error ? const Color(0xFFF2B8B5) : const Color(0xFFB8E3D8),
      ),
    ),
    child: Text(
      message,
      style: TextStyle(
        color: error ? const Color(0xFFB42318) : const Color(0xFF17685F),
      ),
    ),
  );
}

class _KitchenEmpty extends StatelessWidget {
  const _KitchenEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28),
    child: Column(
      children: [
        const Icon(Icons.soup_kitchen_outlined, size: 36, color: indigo),
        const SizedBox(height: 8),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF667085)),
        ),
      ],
    ),
  );
}

class _KitchenError extends StatelessWidget {
  const _KitchenError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFB42318), size: 36),
          const SizedBox(height: 10),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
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
