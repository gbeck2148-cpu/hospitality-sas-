import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/idempotency_key.dart';
import '../ui/mobile_theme.dart';

class TourismPartnerScreen extends StatefulWidget {
  const TourismPartnerScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<TourismPartnerScreen> createState() => _TourismPartnerScreenState();
}

class _TourismPartnerScreenState extends State<TourismPartnerScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<Map<String, dynamic>> _availability = [];
  List<Map<String, dynamic>> _bookings = [];
  List<Map<String, dynamic>> _vouchers = [];
  List<Map<String, dynamic>> _invoices = [];
  List<Map<String, dynamic>> _statements = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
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
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getRows(
          'tourism-partner/availability',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'tourism-partner/bookings',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'tourism-partner/vouchers',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'tourism-partner/invoices',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'tourism-partner/commission-statements',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _availability = responses[0] as List<Map<String, dynamic>>;
        _bookings = responses[1] as List<Map<String, dynamic>>;
        _vouchers = responses[2] as List<Map<String, dynamic>>;
        _invoices = responses[3] as List<Map<String, dynamic>>;
        _statements = responses[4] as List<Map<String, dynamic>>;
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

  Future<void> _createBooking() async {
    if (_availability.isEmpty) {
      setState(() => _error = 'No open departures are currently available.');
      return;
    }
    String? departureId;
    final travelersController = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create partner booking'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: departureId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Departure'),
                items: [
                  for (final departure in _availability)
                    if (_string(departure, 'departureId') case final String id)
                      DropdownMenuItem(
                        value: id,
                        child: Text(
                          '${_string(departure, 'packageName') ?? 'Package'} · '
                          '${_string(departure, 'startsOn') ?? ''}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                ],
                onChanged: (value) => setDialogState(() => departureId = value),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextField(
                controller: travelersController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Traveler count'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: departureId == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) {
      travelersController.dispose();
      return;
    }
    if (departureId == null) {
      travelersController.dispose();
      setState(() => _error = 'Choose an open departure.');
      return;
    }
    final travelerCount = int.tryParse(travelersController.text.trim());
    travelersController.dispose();
    if (travelerCount == null || travelerCount <= 0) {
      setState(() => _error = 'Enter a positive traveler count.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await hospitalityApi.postJson(
        'tourism-partner/bookings',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'idempotencyKey': newIdempotencyKey(),
          'departureId': departureId,
          'travelerCount': travelerCount,
        },
      );
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _uploadTravelers(Map<String, dynamic> booking) async {
    final bookingId = _string(booking, 'id');
    if (bookingId == null || _saving) return;
    final travelerCount =
        (booking['travelerCount'] is num
                ? (booking['travelerCount'] as num).toInt()
                : int.tryParse('${booking['travelerCount'] ?? ''}') ?? 1)
            .clamp(1, 50)
            .toInt();
    final firstNameControllers = List.generate(
      travelerCount,
      (_) => TextEditingController(),
    );
    final lastNameControllers = List.generate(
      travelerCount,
      (_) => TextEditingController(),
    );
    final passportControllers = List.generate(
      travelerCount,
      (_) => TextEditingController(),
    );
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Upload travelers'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$travelerCount traveler${travelerCount == 1 ? '' : 's'} in this booking',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              for (var index = 0; index < travelerCount; index++) ...[
                const SizedBox(height: MobileSpacing.sm),
                Text(
                  'Traveler ${index + 1}',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: MobileSpacing.xxsPlus),
                TextField(
                  controller: firstNameControllers[index],
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'First name'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: lastNameControllers[index],
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Last name'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: passportControllers[index],
                  decoration: const InputDecoration(
                    labelText: 'Passport / ID number (optional)',
                  ),
                ),
              ],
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
            child: const Text('Upload'),
          ),
        ],
      ),
    );
    final travelers = <Map<String, dynamic>>[];
    for (var index = 0; index < travelerCount; index++) {
      final firstName = firstNameControllers[index].text.trim();
      final lastName = lastNameControllers[index].text.trim();
      final passport = passportControllers[index].text.trim();
      travelers.add({
        'firstName': firstName,
        'lastName': lastName,
        'passportNumber': passport.isEmpty ? null : passport,
      });
    }
    for (final controller in [
      ...firstNameControllers,
      ...lastNameControllers,
      ...passportControllers,
    ]) {
      controller.dispose();
    }
    if (result != true) return;
    if (travelers.any(
      (traveler) =>
          (traveler['firstName'] as String).isEmpty ||
          (traveler['lastName'] as String).isEmpty,
    )) {
      setState(
        () => _error = 'Enter a first name and last name for every traveler.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await hospitalityApi.postJsonList(
        'tourism-partner/bookings/$bookingId/travelers',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: travelers,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Traveler uploaded.')));
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Tourism partners'),
      actions: [
        IconButton(
          tooltip: 'Refresh partner portal',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
      bottom: TabBar(
        controller: _tabs,
        isScrollable: true,
        tabs: const [
          Tab(text: 'Availability'),
          Tab(text: 'Bookings'),
          Tab(text: 'Vouchers'),
          Tab(text: 'Commissions'),
        ],
      ),
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _saving ? null : _createBooking,
      icon: const Icon(Icons.add),
      label: const Text('Create booking'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _PartnerError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: TabBarView(
              controller: _tabs,
              children: [
                _buildAvailability(),
                _buildBookings(),
                _buildVouchers(),
                _buildStatements(),
              ],
            ),
          ),
  );

  Widget _buildAvailability() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_availability.isEmpty)
        const _PartnerEmpty(
          title: 'No open departures',
          detail: 'No departures are currently available.',
        )
      else
        for (final departure in _availability) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(MobileSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _string(departure, 'packageName') ??
                        _string(departure, 'packageCode') ??
                        'Package',
                    style: const TextStyle(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: MobileSpacing.xxs),
                  Text(
                    '${_string(departure, 'destinationName') ?? ''} · '
                    '${_string(departure, 'startsOn') ?? ''} to '
                    '${_string(departure, 'endsOn') ?? ''}',
                  ),
                  const SizedBox(height: MobileSpacing.xxsPlus),
                  Text(
                    '${departure['remainingCapacity'] ?? 0} places remaining',
                  ),
                  if (departure['netRatePerTraveler'] != null)
                    Text(
                      'Net rate: ${_string(departure, 'currencyCode') ?? ''} '
                      '${departure['netRatePerTraveler']}',
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildBookings() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_bookings.isEmpty)
        const _PartnerEmpty(
          title: 'No partner bookings',
          detail: 'Create a booking from an open departure.',
        )
      else
        for (final booking in _bookings) ...[
          Card(
            child: ListTile(
              title: Text(
                _string(booking, 'bookingReference') ?? 'Booking',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_string(booking, 'packageName') ?? 'Package'} · '
                '${_string(booking, 'status') ?? 'Unknown'}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${_string(booking, 'currencyCode') ?? ''} '
                    '${booking['balance'] ?? 0}',
                  ),
                  const SizedBox(width: MobileSpacing.xxs),
                  IconButton(
                    tooltip: 'Upload travelers',
                    onPressed: _saving ? null : () => _uploadTravelers(booking),
                    icon: const Icon(Icons.person_add_alt_1_outlined),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildVouchers() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_vouchers.isEmpty)
        const _PartnerEmpty(
          title: 'No vouchers',
          detail: 'No vouchers have been issued.',
        )
      else
        for (final voucher in _vouchers) ...[
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.confirmation_number_outlined,
                color: indigo,
              ),
              title: Text(
                _string(voucher, 'voucherNumber') ?? 'Voucher',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              trailing: Text(_string(voucher, 'status') ?? 'Unknown'),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildStatements() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_invoices.isNotEmpty) ...[
        const Text(
          'Invoices',
          style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: MobileSpacing.xs),
        for (final invoice in _invoices) ...[
          Card(
            child: ListTile(
              title: Text(_string(invoice, 'invoiceNumber') ?? 'Invoice'),
              subtitle: Text(
                '${_string(invoice, 'status') ?? 'Unknown'} · '
                'balance ${invoice['balance'] ?? 0}',
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
        const SizedBox(height: MobileSpacing.xs),
      ],
      const Text(
        'Commission statements',
        style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: MobileSpacing.xs),
      if (_statements.isEmpty)
        const _PartnerEmpty(
          title: 'No commission statements',
          detail: 'No commission statements are currently available.',
        )
      else
        for (final statement in _statements) ...[
          Card(
            child: ListTile(
              title: Text(
                'Commission ${_string(statement, 'currencyCode') ?? ''} '
                '${statement['commissionAmount'] ?? 0}',
              ),
              subtitle: Text(
                '${_string(statement, 'invoiceStatus') ?? 'Unknown'} · '
                'balance ${statement['invoiceBalance'] ?? 0}',
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );
}

class _PartnerEmpty extends StatelessWidget {
  const _PartnerEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.handshake_outlined,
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

class _PartnerError extends StatelessWidget {
  const _PartnerError({required this.message, required this.onRetry});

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
