import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/time_off_request.dart';
import '../ui/mobile_theme.dart';

class TimeOffScreen extends StatefulWidget {
  const TimeOffScreen({super.key, required this.session, this.venueId});

  final MobileSession session;
  final String? venueId;

  @override
  State<TimeOffScreen> createState() => _TimeOffScreenState();
}

class _TimeOffScreenState extends State<TimeOffScreen> {
  List<TimeOffRequest> _requests = [];
  List<Map<String, dynamic>> _staff = [];
  String? _currentStaffMemberId;
  String _statusFilter = 'All';
  String? _loadError;
  String? _actionError;
  String? _busyAction;
  bool _isManager = false;
  bool _needsStaffProfile = false;
  bool _loading = true;
  final Map<String, List<String>> _conflicts = {};

  static const _statuses = [
    'All',
    'Pending',
    'Approved',
    'Rejected',
    'Cancelled',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool showLoading = true}) async {
    if (!mounted) return;
    setState(() {
      if (showLoading) _loading = true;
      _loadError = null;
    });

    try {
      final identity = await hospitalityApi.getJson(
        'auth/me',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (identity is! Map) {
        throw const FormatException('The account response is invalid.');
      }
      final role = _stringValue(identity, ['role']);
      final currentStaffMemberId = _stringValue(identity, ['staffMemberId']);
      final isManager = role == 'Owner' || role == 'Manager';

      if (!isManager && currentStaffMemberId == null) {
        if (!mounted) return;
        setState(() {
          _isManager = false;
          _currentStaffMemberId = null;
          _needsStaffProfile = true;
          _requests = [];
          _staff = [];
          _loading = false;
        });
        return;
      }

      final requestFuture = hospitalityApi.getRows(
        'time-off?page=1&pageSize=100',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      final staffFuture = isManager && widget.venueId != null
          ? hospitalityApi.getRows(
              'staff-members?page=1&pageSize=100',
              principal: ApiPrincipal.tenant,
              tenant: widget.session.tenant,
              query: {'venueId': widget.venueId!},
            )
          : Future.value(<Map<String, dynamic>>[]);
      final results = await Future.wait<dynamic>([
        requestFuture,
        if (isManager) staffFuture,
      ]);
      final requests = (results.first as List<Map<String, dynamic>>)
          .map(TimeOffRequest.fromJson)
          .toList();
      final staff = isManager
          ? results[1] as List<Map<String, dynamic>>
          : <Map<String, dynamic>>[];

      if (!mounted) return;
      setState(() {
        _isManager = isManager;
        _currentStaffMemberId = currentStaffMemberId;
        _needsStaffProfile = false;
        _requests = requests;
        _staff = staff;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error.toString();
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> get _activeStaff => _staff
      .where((member) => _stringValue(member, ['employmentStatus']) == 'Active')
      .toList();

  List<TimeOffRequest> get _filteredRequests => _statusFilter == 'All'
      ? _requests
      : _requests
            .where(
              (request) =>
                  request.normalizedStatus == _statusFilter.toLowerCase(),
            )
            .toList();

  Future<void> _createRequest() async {
    final draft = await showModalBottomSheet<_TimeOffRequestDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _TimeOffRequestForm(
        isManager: _isManager,
        currentStaffMemberId: _currentStaffMemberId,
        staff: _activeStaff,
      ),
    );
    if (!mounted || draft == null) return;

    final body = timeOffRequestPayload(
      staffMemberId: draft.staffMemberId,
      startsOn: draft.startsOn,
      endsOnInclusive: draft.endsOnInclusive,
      reason: draft.reason,
    );
    await _performAction('request', 'Time-off request submitted.', () async {
      await hospitalityApi.postJson(
        'time-off',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: body,
      );
    });
  }

  Future<void> _checkConflicts(TimeOffRequest request) async {
    setState(() {
      _busyAction = 'conflicts-${request.id}';
      _actionError = null;
    });
    try {
      final result = await hospitalityApi.getJson(
        'time-off/${request.id}/conflicts',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (result is! Map || result['conflictingAssignmentIds'] is! List) {
        throw const FormatException(
          'The conflict check returned an invalid response.',
        );
      }
      final ids = (result['conflictingAssignmentIds'] as List)
          .whereType<String>()
          .toList();
      if (!mounted) return;
      setState(() => _conflicts[request.id] = ids);
    } catch (error) {
      if (mounted) setState(() => _actionError = error.toString());
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _reviewRequest(TimeOffRequest request) async {
    if (!request.canBeReviewed(
      isManager: _isManager,
      hasReviewerProfile: _currentStaffMemberId != null,
    )) {
      setState(
        () => _actionError =
            'Link your account to a staff profile before reviewing requests.',
      );
      return;
    }

    final decision = await showDialog<_TimeOffReviewDecision>(
      context: context,
      builder: (_) => const _TimeOffReviewDialog(),
    );
    if (!mounted || decision == null) return;

    await _performAction(
      'review-${request.id}',
      decision.approve ? 'Request approved.' : 'Request rejected.',
      () async {
        await hospitalityApi.postJson(
          'time-off/${request.id}/review',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {
            'approve': decision.approve,
            'notes': decision.notes.isEmpty ? null : decision.notes,
          },
        );
      },
    );
  }

  Future<void> _cancelRequest(TimeOffRequest request) async {
    if (!request.canBeCancelled(
      isManager: _isManager,
      currentStaffMemberId: _currentStaffMemberId,
    )) {
      setState(() => _actionError = 'This request can no longer be cancelled.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel time-off request?'),
        content: const Text(
          'This will mark the request as cancelled. This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep request'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel request'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    await _performAction(
      'cancel-${request.id}',
      'Request cancelled.',
      () async {
        await hospitalityApi.postJson(
          'time-off/${request.id}/cancel',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: const {},
        );
      },
    );
  }

  Future<void> _performAction(
    String action,
    String successMessage,
    Future<void> Function() run,
  ) async {
    setState(() {
      _busyAction = action;
      _actionError = null;
    });
    try {
      await run();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
      await _load(showLoading: false);
    } catch (error) {
      if (mounted) setState(() => _actionError = error.toString());
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  String _staffName(String staffMemberId) {
    for (final member in _staff) {
      if (_stringValue(member, ['id']) == staffMemberId) {
        final firstName = _stringValue(member, ['firstName']) ?? '';
        final lastName = _stringValue(member, ['lastName']) ?? '';
        final fullName = '$firstName $lastName'.trim();
        if (fullName.isNotEmpty) return fullName;
      }
    }
    return staffMemberId.length > 8
        ? staffMemberId.substring(0, 8)
        : staffMemberId;
  }

  String _formatDate(DateTime date) {
    final localDate = DateTime(date.year, date.month, date.day);
    return MaterialLocalizations.of(context).formatMediumDate(localDate);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Time off'),
      actions: [
        IconButton(
          tooltip: 'Refresh time-off requests',
          onPressed: _loading ? null : () => _load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: RefreshIndicator(onRefresh: _load, child: _buildBody()),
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
    if (_loadError != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(MobileSpacing.lg),
        children: [
          _Notice(
            icon: Icons.error_outline,
            color: Theme.of(context).colorScheme.error,
            message: _loadError!,
          ),
          const SizedBox(height: MobileSpacing.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => _load(),
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ),
        ],
      );
    }

    final canSubmit =
        !_needsStaffProfile &&
        (!_isManager || _activeStaff.isNotEmpty) &&
        _busyAction == null;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        MobileSpacing.sectionTop,
        MobileSpacing.sectionTop,
        MobileSpacing.sectionTop,
        MobileSpacing.xlPlus,
      ),
      children: [
        if (_actionError != null) ...[
          _Notice(
            icon: Icons.error_outline,
            color: Theme.of(context).colorScheme.error,
            message: _actionError!,
          ),
          const SizedBox(height: MobileSpacing.sm),
        ],
        if (_needsStaffProfile)
          const _Notice(
            icon: Icons.person_outline,
            color: MobilePalette.alternateWarningText,
            message:
                'Your account is not linked to a staff profile. Ask an owner or manager to link it in User access before requesting time off.',
          ),
        if (_isManager && _currentStaffMemberId == null)
          const _Notice(
            icon: Icons.info_outline,
            color: MobilePalette.alternateWarningText,
            message:
                'Your account can manage requests, but approving them requires a linked staff profile.',
          ),
        Row(
          children: [
            Expanded(
              child: Text(
                'Time-off requests',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: canSubmit ? _createRequest : null,
              icon: const Icon(Icons.add, size: MobileIconSize.smallPlus),
              label: const Text('Request'),
            ),
          ],
        ),
        const SizedBox(height: MobileSpacing.xxsPlus),
        Text(
          'Submit a request, check scheduling conflicts, and track its review status.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: MobilePalette.mutedText),
        ),
        const SizedBox(height: MobileSpacing.sectionTop),
        if (_isManager && widget.venueId == null)
          const _Notice(
            icon: Icons.store_outlined,
            color: MobilePalette.alternateWarningText,
            message:
                'Select a venue in the tenant workspace before requesting time off for staff.',
          ),
        if (_isManager && widget.venueId != null && _activeStaff.isEmpty)
          const _Notice(
            icon: Icons.groups_outlined,
            color: MobilePalette.alternateWarningText,
            message:
                'There are no active staff profiles available for a new request.',
          ),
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
        if (_filteredRequests.isEmpty)
          _Notice(
            icon: Icons.beach_access_outlined,
            color: MobilePalette.mutedText,
            message: _requests.isEmpty
                ? 'No time-off requests yet. Submit a request to get started.'
                : 'No ${_statusFilter.toLowerCase()} requests found.',
          )
        else
          for (final request in _filteredRequests) ...[
            _requestCard(request),
            const SizedBox(height: MobileSpacing.buttonVertical),
          ],
      ],
    );
  }

  Widget _requestCard(TimeOffRequest request) {
    final canReview = request.canBeReviewed(
      isManager: _isManager,
      hasReviewerProfile: _currentStaffMemberId != null,
    );
    final canCancel = request.canBeCancelled(
      isManager: _isManager,
      currentStaffMemberId: _currentStaffMemberId,
    );
    final isBusy = _busyAction != null;
    final conflicts = _conflicts[request.id];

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
                    _staffName(request.staffMemberId),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _StatusBadge(status: request.status),
              ],
            ),
            const SizedBox(height: MobileSpacing.xs),
            Text(
              '${_formatDate(request.startsAt.toUtc())} – '
              '${_formatDate(request.inclusiveEndDate)}',
              style: const TextStyle(color: MobilePalette.neutralText),
            ),
            if (request.reason?.trim().isNotEmpty == true) ...[
              const SizedBox(height: MobileSpacing.compact),
              Text(
                request.reason!,
                style: const TextStyle(color: MobilePalette.mutedText),
              ),
            ],
            if (request.reviewerNotes?.trim().isNotEmpty == true) ...[
              const SizedBox(height: MobileSpacing.compact),
              Text(
                'Review note: ${request.reviewerNotes}',
                style: const TextStyle(color: MobilePalette.mutedText),
              ),
            ],
            const SizedBox(height: MobileSpacing.sm),
            Wrap(
              spacing: MobileSpacing.xs,
              runSpacing: MobileSpacing.xs,
              children: [
                OutlinedButton.icon(
                  onPressed: isBusy ? null : () => _checkConflicts(request),
                  icon: _busyAction == 'conflicts-${request.id}'
                      ? const SizedBox(
                          width: MobileSpacing.md,
                          height: MobileSpacing.md,
                          child: CircularProgressIndicator(
                            strokeWidth: MobileLayout.progressStrokeWidth,
                          ),
                        )
                      : const Icon(
                          Icons.event_busy_outlined,
                          size: MobileIconSize.small,
                        ),
                  label: const Text('Conflicts'),
                ),
                if (_isManager && request.normalizedStatus == 'pending')
                  FilledButton.tonal(
                    onPressed: isBusy || !canReview
                        ? null
                        : () => _reviewRequest(request),
                    child: const Text('Review'),
                  ),
                if (canCancel)
                  TextButton(
                    onPressed: isBusy ? null : () => _cancelRequest(request),
                    child: const Text('Cancel request'),
                  ),
              ],
            ),
            if (conflicts != null) ...[
              const Divider(height: MobileSpacing.lgPlus),
              Text(
                conflicts.isEmpty
                    ? 'No scheduling conflicts found.'
                    : '${conflicts.length} conflicting shift assignment'
                          '${conflicts.length == 1 ? '' : 's'}',
                style: TextStyle(
                  color: conflicts.isEmpty
                      ? MobilePalette.strongSuccessText
                      : MobilePalette.alternateWarningText,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (conflicts.isNotEmpty) ...[
                const SizedBox(height: MobileSpacing.xxsPlus),
                for (final id in conflicts)
                  Padding(
                    padding: const EdgeInsets.only(top: MobileSpacing.tight),
                    child: Text(
                      id,
                      style: const TextStyle(
                        color: MobilePalette.mutedText,
                        fontSize: MobileTypography.bodySmall,
                      ),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _TimeOffRequestDraft {
  const _TimeOffRequestDraft({
    required this.staffMemberId,
    required this.startsOn,
    required this.endsOnInclusive,
    required this.reason,
  });

  final String staffMemberId;
  final DateTime startsOn;
  final DateTime endsOnInclusive;
  final String reason;
}

class _TimeOffRequestForm extends StatefulWidget {
  const _TimeOffRequestForm({
    required this.isManager,
    required this.currentStaffMemberId,
    required this.staff,
  });

  final bool isManager;
  final String? currentStaffMemberId;
  final List<Map<String, dynamic>> staff;

  @override
  State<_TimeOffRequestForm> createState() => _TimeOffRequestFormState();
}

class _TimeOffRequestFormState extends State<_TimeOffRequestForm> {
  late DateTime _startsOn;
  late DateTime _endsOn;
  late String? _staffMemberId;
  final _reasonController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _startsOn = DateTime(today.year, today.month, today.day);
    _endsOn = _startsOn;
    _staffMemberId = widget.isManager ? null : widget.currentStaffMemberId;
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _selectDates() async {
    final today = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 20),
      lastDate: DateTime(today.year + 20),
      initialDateRange: DateTimeRange(start: _startsOn, end: _endsOn),
      helpText: 'Select time-off dates',
      saveText: 'Apply',
    );
    if (range == null || !mounted) return;
    setState(() {
      _startsOn = DateTime(
        range.start.year,
        range.start.month,
        range.start.day,
      );
      _endsOn = DateTime(range.end.year, range.end.month, range.end.day);
    });
  }

  String _formatDate(DateTime date) =>
      MaterialLocalizations.of(context).formatMediumDate(date);

  String _staffName(Map<String, dynamic> member) {
    final first = _stringValue(member, ['firstName']) ?? '';
    final last = _stringValue(member, ['lastName']) ?? '';
    return '$first $last'.trim();
  }

  @override
  Widget build(BuildContext context) {
    final hasStaff = widget.isManager
        ? widget.staff.any(
            (member) => _stringValue(member, ['id']) == _staffMemberId,
          )
        : _staffMemberId != null;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          MobileSpacing.lg,
          MobileSpacing.xs,
          MobileSpacing.lg,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Request time off',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: MobileSpacing.sectionTop),
              if (widget.isManager)
                DropdownButtonFormField<String>(
                  initialValue: _staffMemberId,
                  decoration: const InputDecoration(labelText: 'Staff member'),
                  items: [
                    for (final member in widget.staff)
                      DropdownMenuItem(
                        value: _stringValue(member, ['id']),
                        child: Text(_staffName(member)),
                      ),
                  ],
                  onChanged: (value) => setState(() => _staffMemberId = value),
                )
              else
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.person_outline),
                  title: Text('Requesting for your linked staff profile'),
                ),
              const SizedBox(height: MobileSpacing.buttonVertical),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.date_range_outlined),
                title: const Text('Dates'),
                subtitle: Text(
                  '${_formatDate(_startsOn)} – ${_formatDate(_endsOn)}',
                ),
                trailing: const Icon(Icons.edit_calendar_outlined),
                onTap: _selectDates,
              ),
              const Text(
                'The final date is included in your request.',
                style: TextStyle(
                  color: MobilePalette.mutedText,
                  fontSize: MobileTypography.bodySmall,
                ),
              ),
              const SizedBox(height: MobileSpacing.fieldInset),
              TextField(
                controller: _reasonController,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Reason (optional)',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: MobileSpacing.lg),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Dismiss'),
                  ),
                  const SizedBox(width: MobileSpacing.xs),
                  FilledButton(
                    onPressed: hasStaff
                        ? () => Navigator.pop(
                            context,
                            _TimeOffRequestDraft(
                              staffMemberId: _staffMemberId!,
                              startsOn: _startsOn,
                              endsOnInclusive: _endsOn,
                              reason: _reasonController.text,
                            ),
                          )
                        : null,
                    child: const Text('Submit request'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimeOffReviewDecision {
  const _TimeOffReviewDecision({required this.approve, required this.notes});

  final bool approve;
  final String notes;
}

class _TimeOffReviewDialog extends StatefulWidget {
  const _TimeOffReviewDialog();

  @override
  State<_TimeOffReviewDialog> createState() => _TimeOffReviewDialogState();
}

class _TimeOffReviewDialogState extends State<_TimeOffReviewDialog> {
  bool _approve = true;
  final _notesController = TextEditingController();

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Review request'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: true,
                label: Text('Approve'),
                icon: Icon(Icons.check_circle_outline),
              ),
              ButtonSegment(
                value: false,
                label: Text('Reject'),
                icon: Icon(Icons.cancel_outlined),
              ),
            ],
            selected: {_approve},
            onSelectionChanged: (selection) =>
                setState(() => _approve = selection.first),
          ),
          const SizedBox(height: MobileSpacing.md),
          TextField(
            controller: _notesController,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Notes (optional)',
              alignLabelWithHint: true,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Back'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(
          context,
          _TimeOffReviewDecision(
            approve: _approve,
            notes: _notesController.text.trim(),
          ),
        ),
        child: Text(_approve ? 'Approve request' : 'Reject request'),
      ),
    ],
  );
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (status.toLowerCase()) {
      'pending' => (
        MobilePalette.warningSurface,
        MobilePalette.warningTextDark,
      ),
      'approved' => (
        MobilePalette.successContainer,
        MobilePalette.strongSuccessText,
      ),
      'rejected' => (MobilePalette.errorContainer, MobilePalette.errorText),
      'cancelled' => (MobilePalette.neutralSurface, MobilePalette.neutralText),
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

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.color,
    required this.message,
  });

  final IconData icon;
  final Color color;
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(MobileRadius.compactLarge),
      border: Border.all(color: color.withValues(alpha: 0.25)),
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

String? _stringValue(Map value, List<String> keys) {
  for (final key in keys) {
    final item = value[key];
    if (item is String && item.isNotEmpty) return item;
  }
  return null;
}
