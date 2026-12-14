import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/mobile_image_upload.dart';
import '../data/staff_profile_payload.dart';
import '../ui/network_photo.dart';
import '../ui/mobile_theme.dart';

class _StaffSaveResult {
  const _StaffSaveResult({required this.saved, this.message});

  final bool saved;
  final String? message;
}

class StaffManagementScreen extends StatefulWidget {
  const StaffManagementScreen({
    super.key,
    required this.session,
    required this.venues,
    this.initialVenueId,
  });

  final MobileSession session;
  final List<Map<String, dynamic>> venues;
  final String? initialVenueId;

  @override
  State<StaffManagementScreen> createState() => _StaffManagementScreenState();
}

class _StaffManagementScreenState extends State<StaffManagementScreen> {
  late Future<List<Map<String, dynamic>>> _staff;
  String _search = '';
  String _status = 'All';
  bool _canManageCompensation = false;

  @override
  void initState() {
    super.initState();
    _staff = _loadStaff();
    _loadCompensationAccess();
  }

  Future<void> _loadCompensationAccess() async {
    try {
      final identity = await hospitalityApi.getJson(
        'auth/me',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (!mounted || identity is! Map) return;
      setState(
        () => _canManageCompensation =
            _staffValue(Map<String, dynamic>.from(identity), ['role']) ==
            'Owner',
      );
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> _loadStaff() => hospitalityApi.getRows(
    'staff-members?page=1&pageSize=100',
    principal: ApiPrincipal.tenant,
    tenant: widget.session.tenant,
  );

  Future<void> _refresh() async {
    await _loadCompensationAccess();
    final request = _loadStaff();
    setState(() => _staff = request);
    try {
      await request;
    } on ApiFailure catch (error) {
      if (mounted) {
        _showStaffMessage(context, error.message);
      }
    } catch (error) {
      if (mounted) {
        _showStaffMessage(context, 'Could not refresh staff: $error');
      }
    }
  }

  Future<void> _editStaff([Map<String, dynamic>? record]) async {
    if (record == null && widget.venues.isEmpty) {
      _showStaffMessage(
        context,
        'Add a venue before creating a staff profile.',
      );
      return;
    }
    final result = await Navigator.of(context).push<_StaffSaveResult>(
      MaterialPageRoute(
        builder: (_) => StaffEditorScreen(
          session: widget.session,
          venues: widget.venues,
          initialVenueId: widget.initialVenueId,
          record: record,
        ),
      ),
    );
    if (!mounted || result?.saved != true) return;
    await _refresh();
    if (!mounted || result?.message == null) return;
    _showStaffMessage(context, result!.message!);
  }

  Future<void> _changeEmploymentStatus(String id, String status) async {
    try {
      if (status == 'Terminated') {
        final values = await _promptTermination();
        if (!mounted || values == null) return;
        await hospitalityApi.postJson(
          'staff-members/$id/terminate',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: values,
        );
        if (!mounted) return;
        _showStaffMessage(context, 'Staff member terminated.');
      } else {
        final today = DateTime.now();
        final rehireDate = await showDatePicker(
          context: context,
          initialDate: today,
          firstDate: DateTime(today.year - 20),
          lastDate: DateTime(today.year + 5),
          helpText: 'Select rehire date',
        );
        if (!mounted || rehireDate == null) return;
        await hospitalityApi.postJson(
          'staff-members/$id/rehire',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {'rehireDate': _staffDateOnly(rehireDate)},
        );
        if (!mounted) return;
        _showStaffMessage(context, 'Staff member rehired.');
      }
      await _refresh();
    } on ApiFailure catch (error) {
      if (mounted) _showStaffMessage(context, error.message);
    } catch (error) {
      if (mounted) {
        _showStaffMessage(context, 'Could not update employment: $error');
      }
    }
  }

  Future<void> _openCompensation(Map<String, dynamic> record) async {
    if (!_canManageCompensation) return;
    final id = _staffValue(record, ['id']);
    if (id == null) return;
    List<Map<String, dynamic>> history = [];
    try {
      history = await hospitalityApi.getRows(
        'staff-members/$id/compensation',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
    } catch (_) {}
    if (!mounted) return;
    String? payType;
    final hourlyController = TextEditingController();
    final salaryController = TextEditingController();
    var effectiveDate = _staffDateOnly(DateTime.now());
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            'Compensation · ${_staffValue(record, ['firstName']) ?? ''} '
            '${_staffValue(record, ['lastName']) ?? ''}',
          ),
          content: SizedBox(
            width: MobileLayout.dialogWidth(context),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: payType,
                    decoration: const InputDecoration(labelText: 'Pay type'),
                    items: const [
                      DropdownMenuItem(value: 'Hourly', child: Text('Hourly')),
                      DropdownMenuItem(value: 'Salary', child: Text('Salary')),
                    ],
                    onChanged: (value) => setDialogState(() => payType = value),
                  ),
                  const SizedBox(height: MobileSpacing.xs),
                  if (payType == 'Hourly')
                    TextField(
                      controller: hourlyController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Hourly rate',
                      ),
                    )
                  else if (payType == 'Salary')
                    TextField(
                      controller: salaryController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Annual salary',
                      ),
                    ),
                  const SizedBox(height: MobileSpacing.xs),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final selected = await showDatePicker(
                        context: context,
                        initialDate:
                            DateTime.tryParse(effectiveDate) ?? DateTime.now(),
                        firstDate: MobileDateBounds.earliest(),
                        lastDate: MobileDateBounds.latest(),
                      );
                      if (selected != null) {
                        setDialogState(
                          () => effectiveDate = _staffDateOnly(selected),
                        );
                      }
                    },
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text('Effective · $effectiveDate'),
                  ),
                  if (history.isNotEmpty) ...[
                    const SizedBox(height: MobileSpacing.sm),
                    const Text(
                      'History',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    for (final item in history)
                      Text(
                        '${_staffValue(item, ['payType']) ?? ''} · '
                        '${_staffValue(item, ['hourlyRate']) ?? _staffValue(item, ['annualSalary']) ?? ''} · '
                        '${_staffValue(item, ['effectiveFrom']) ?? ''}',
                        style: const TextStyle(
                          color: MobilePalette.mutedText,
                          fontSize: MobileTypography.bodySmall,
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed:
                  (payType == 'Hourly'
                          ? double.tryParse(hourlyController.text.trim())
                          : payType == 'Salary'
                          ? double.tryParse(salaryController.text.trim())
                          : null) ==
                      null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final hourlyValue = hourlyController.text.trim();
    final salaryValue = salaryController.text.trim();
    hourlyController.dispose();
    salaryController.dispose();
    if (result != true || !mounted) return;
    final selectedPayType = payType;
    if (selectedPayType == null) {
      _showStaffMessage(context, 'Choose a pay type.');
      return;
    }
    final hourly = double.tryParse(hourlyValue);
    final salary = double.tryParse(salaryValue);
    try {
      await hospitalityApi.postJson(
        'staff-members/$id/compensation',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'payType': selectedPayType,
          'hourlyRate': selectedPayType == 'Hourly' ? hourly : null,
          'annualSalary': selectedPayType == 'Salary' ? salary : null,
          'effectiveFrom': effectiveDate,
        },
      );
      if (!mounted) return;
      _showStaffMessage(context, 'Compensation saved.');
    } on ApiFailure catch (error) {
      if (mounted) _showStaffMessage(context, error.message);
    } catch (error) {
      if (mounted) _showStaffMessage(context, error.toString());
    }
  }

  Future<Map<String, dynamic>?> _promptTermination() async {
    final reasonController = TextEditingController();
    final now = DateTime.now();
    var terminationDate = DateTime(now.year, now.month, now.day);
    try {
      return await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Terminate staff member'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate: terminationDate,
                      firstDate: DateTime(now.year - 20),
                      lastDate: DateTime(now.year + 5),
                    );
                    if (date != null) {
                      setDialogState(() => terminationDate = date);
                    }
                  },
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text('Date · ${_staffDateOnly(terminationDate)}'),
                ),
                const SizedBox(height: MobileSpacing.sm),
                TextField(
                  controller: reasonController,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Reason',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final reason = reasonController.text.trim();
                  if (reason.isEmpty) {
                    _showStaffMessage(context, 'Enter a reason to continue.');
                    return;
                  }
                  Navigator.pop(context, {
                    'terminationDate': _staffDateOnly(terminationDate),
                    'reason': reason,
                  });
                },
                child: const Text('Terminate'),
              ),
            ],
          ),
        ),
      );
    } finally {
      reasonController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Staff'),
      actions: [
        IconButton(
          tooltip: 'Refresh staff',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _staff,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const _StaffScrollableMessage(
              child: CircularProgressIndicator(),
            );
          }
          if (snapshot.hasError) {
            return _StaffScrollableMessage(
              child: _StaffErrorPanel(
                title: 'Could not load staff',
                detail: snapshot.error.toString(),
                onRetry: _refresh,
              ),
            );
          }
          final allRecords = snapshot.data ?? [];
          final records = allRecords.where((record) {
            final name =
                ('${_staffValue(record, ['firstName']) ?? ''} '
                        '${_staffValue(record, ['lastName']) ?? ''} '
                        '${_staffValue(record, ['email']) ?? ''}')
                    .toLowerCase();
            final matchesSearch = name.contains(_search.trim().toLowerCase());
            final status = _staffValue(record, ['employmentStatus']) ?? '';
            return matchesSearch && (_status == 'All' || status == _status);
          }).toList();
          if (allRecords.isEmpty) {
            return ListView(
              padding: const EdgeInsets.all(MobileSpacing.lg),
              children: const [
                SizedBox(height: MobileLayout.compactContentHeight),
                _StaffEmptyState(
                  icon: Icons.groups_outlined,
                  title: 'No staff profiles yet',
                  detail: 'Create a profile to start building your team.',
                ),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              MobileSpacing.md,
              MobileSpacing.md,
              MobileSpacing.md,
              100,
            ),
            children: [
              TextField(
                onChanged: (value) => setState(() => _search = value),
                decoration: const InputDecoration(
                  hintText: 'Search staff',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              const SizedBox(height: MobileSpacing.sm),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final status in const [
                      'All',
                      'Active',
                      'OnLeave',
                      'Terminated',
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: MobileSpacing.xs),
                        child: ChoiceChip(
                          label: Text(_staffStatusLabel(status)),
                          selected: _status == status,
                          onSelected: (_) => setState(() => _status = status),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: MobileSpacing.buttonVertical),
              Text(
                '${records.length} ${records.length == 1 ? 'staff member' : 'staff members'}',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: MobilePalette.mutedText,
                ),
              ),
              const SizedBox(height: MobileSpacing.buttonVertical),
              if (records.isEmpty)
                const _StaffEmptyState(
                  icon: Icons.search_off,
                  title: 'No matching staff',
                  detail: 'Try a different name or employment status.',
                )
              else
                for (final record in records) ...[
                  _StaffMemberCard(
                    record: record,
                    onEdit: () => _editStaff(record),
                    onCompensation: _canManageCompensation
                        ? () => _openCompensation(record)
                        : null,
                    onEmploymentAction: (id, status) =>
                        _changeEmploymentStatus(id, status),
                  ),
                  const SizedBox(height: MobileSpacing.xsPlus),
                ],
            ],
          );
        },
      ),
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _editStaff(),
      icon: const Icon(Icons.person_add_alt_1),
      label: const Text('Add staff'),
    ),
  );
}

class _StaffMemberCard extends StatelessWidget {
  const _StaffMemberCard({
    required this.record,
    required this.onEdit,
    required this.onEmploymentAction,
    this.onCompensation,
  });

  final Map<String, dynamic> record;
  final VoidCallback onEdit;
  final VoidCallback? onCompensation;
  final Future<void> Function(String id, String status) onEmploymentAction;

  @override
  Widget build(BuildContext context) {
    final id = _staffValue(record, ['id']);
    final firstName = _staffValue(record, ['firstName']) ?? '';
    final lastName = _staffValue(record, ['lastName']) ?? '';
    final name = '$firstName $lastName'.trim();
    final status = _staffValue(record, ['employmentStatus']) ?? 'Active';
    final employmentType = _staffValue(record, ['employmentType']);
    final title = _staffValue(record, ['positionTitle']);
    final photoUrl = _staffValue(record, ['photoUrl']);
    final roles = record['operationalRoles'];
    final roleNames = roles is List
        ? roles
              .whereType<Map>()
              .map((role) => role['name'])
              .whereType<String>()
              .join(', ')
        : '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          MobileSpacing.fieldInset,
          MobileSpacing.sm,
          MobileSpacing.xs,
          MobileSpacing.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: MobilePalette.infoSurface,
                  foregroundColor: indigo,
                  child: photoUrl != null && photoUrl.isNotEmpty
                      ? NetworkPhoto(
                          url: photoUrl,
                          size: MobileIconSize.hero,
                          borderRadius: 20,
                          placeholderIcon: Icons.person_outline,
                        )
                      : Text(
                          '${firstName.isEmpty ? '' : firstName[0]}'
                          '${lastName.isEmpty ? '' : lastName[0]}',
                        ),
                ),
                const SizedBox(width: MobileSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty ? 'Staff member' : name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: enamel,
                        ),
                      ),
                      if (_staffValue(record, ['email']) case final email?)
                        Text(
                          email,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Staff actions',
                  onSelected: (action) {
                    if (action == 'edit') onEdit();
                    if (action == 'compensation' && onCompensation != null) {
                      onCompensation!();
                    }
                    if (id != null && action == 'terminate') {
                      onEmploymentAction(id, 'Terminated');
                    }
                    if (id != null && action == 'rehire') {
                      onEmploymentAction(id, 'Active');
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Edit profile'),
                    ),
                    if (onCompensation != null)
                      const PopupMenuItem(
                        value: 'compensation',
                        child: Text('Compensation'),
                      ),
                    if (status == 'Terminated')
                      const PopupMenuItem(
                        value: 'rehire',
                        child: Text('Rehire'),
                      )
                    else
                      const PopupMenuItem(
                        value: 'terminate',
                        child: Text('Terminate'),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: MobileSpacing.buttonVertical),
            Wrap(
              spacing: 7,
              runSpacing: MobileSpacing.xxsPlus,
              children: [
                _StaffStatusChip(_staffStatusLabel(status)),
                if (employmentType != null)
                  _StaffStatusChip(_staffEmploymentTypeLabel(employmentType)),
                if (title != null && title.isNotEmpty) _StaffStatusChip(title),
                if (roleNames.isNotEmpty) _StaffStatusChip(roleNames),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class StaffEditorScreen extends StatefulWidget {
  const StaffEditorScreen({
    super.key,
    required this.session,
    required this.venues,
    required this.initialVenueId,
    this.record,
  });

  final MobileSession session;
  final List<Map<String, dynamic>> venues;
  final String? initialVenueId;
  final Map<String, dynamic>? record;

  @override
  State<StaffEditorScreen> createState() => _StaffEditorScreenState();
}

class _StaffEditorScreenState extends State<StaffEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _firstName;
  late final TextEditingController _lastName;
  late final TextEditingController _email;
  late final TextEditingController _positionTitle;
  late final Future<List<Map<String, dynamic>>> _roles;
  late String? _venueId;
  late String _employmentType;
  DateTime? _hireDate;
  final Set<String> _selectedRoleIds = {};
  bool _saving = false;
  bool _uploadingPhoto = false;
  String? _error;
  String? _photoUrl;
  MobileImageUpload? _pendingPhoto;

  bool get _editing => widget.record != null;

  @override
  void initState() {
    super.initState();
    final record = widget.record;
    _firstName = TextEditingController(
      text: _staffValue(record ?? {}, ['firstName']) ?? '',
    );
    _lastName = TextEditingController(
      text: _staffValue(record ?? {}, ['lastName']) ?? '',
    );
    _email = TextEditingController(
      text: _staffValue(record ?? {}, ['email']) ?? '',
    );
    _positionTitle = TextEditingController(
      text: _staffValue(record ?? {}, ['positionTitle']) ?? '',
    );
    _photoUrl = _staffValue(record ?? {}, ['photoUrl']);
    _venueId = widget.initialVenueId;
    _employmentType =
        _staffValue(record ?? {}, ['employmentType']) ?? 'FullTime';
    final hireDate = _staffValue(record ?? {}, ['hireDate']);
    _hireDate = hireDate == null ? null : DateTime.tryParse(hireDate);
    final roles = record?['operationalRoles'];
    if (roles is List) {
      _selectedRoleIds.addAll(
        roles.whereType<Map>().map((role) => role['id']).whereType<String>(),
      );
    }
    _roles = hospitalityApi.getRows(
      'staff-members/operational-roles',
      principal: ApiPrincipal.tenant,
      tenant: widget.session.tenant,
    );
  }

  @override
  void dispose() {
    _firstName.dispose();
    _lastName.dispose();
    _email.dispose();
    _positionTitle.dispose();
    super.dispose();
  }

  Future<void> _chooseHireDate() async {
    final today = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _hireDate ?? today,
      firstDate: DateTime(today.year - 80),
      lastDate: DateTime(today.year + 5),
    );
    if (date != null) setState(() => _hireDate = date);
  }

  Future<void> _choosePhoto() async {
    if (_saving || _uploadingPhoto) return;
    setState(() {
      _uploadingPhoto = true;
      _error = null;
    });
    try {
      final image = await MobileImageUpload.pickFromGallery();
      if (image != null && mounted) {
        setState(() => _pendingPhoto = image);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not choose staff photo: $error');
      }
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  Future<void> _uploadPendingPhoto(String staffId) async {
    final image = _pendingPhoto;
    if (image == null) return;
    final response = await image.upload(
      hospitalityApi,
      tenant: widget.session.tenant,
      path: 'staff-members/$staffId/photo',
    );
    if (response is! Map ||
        response['photoUrl'] is! String ||
        (response['photoUrl'] as String).trim().isEmpty) {
      throw const ApiFailure('The staff photo upload response is invalid.');
    }
  }

  Widget _photoPreview() {
    final image = _pendingPhoto;
    if (image == null) {
      return NetworkPhoto(
        url: _photoUrl,
        size: MobileLayout.profileImageSize,
        borderRadius: MobileLayout.profileImageSize / 2,
        placeholderIcon: Icons.person_outline,
      );
    }
    return ClipOval(
      child: SizedBox(
        width: MobileLayout.profileImageSize,
        height: MobileLayout.profileImageSize,
        child: Image.memory(image.bytes, fit: BoxFit.cover),
      ),
    );
  }

  Future<void> _save() async {
    if (_uploadingPhoto || !_formKey.currentState!.validate()) return;
    if (!_editing && _venueId == null) {
      setState(() => _error = 'Choose a venue for this staff member.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final profile = StaffProfileInput(
      firstName: _firstName.text,
      lastName: _lastName.text,
      email: _email.text,
      employmentType: _employmentType,
      positionTitle: _positionTitle.text,
      hireDate: _hireDate,
      operationalRoleIds: _selectedRoleIds,
    );
    try {
      if (_editing) {
        final staffId = _staffValue(widget.record!, ['id']);
        if (staffId == null) {
          throw const ApiFailure('This staff profile does not expose an ID.');
        }
        await hospitalityApi.putJson(
          'staff-members/$staffId',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: profile.updateJson(),
        );
        String? photoError;
        try {
          await _uploadPendingPhoto(staffId);
        } catch (error) {
          photoError = error.toString();
        }
        if (!mounted) return;
        Navigator.pop(
          context,
          _StaffSaveResult(
            saved: true,
            message: photoError == null
                ? 'Staff profile updated.'
                : 'Staff profile updated, but the photo could not be uploaded: '
                      '$photoError',
          ),
        );
        return;
      }

      final response = await hospitalityApi.postJson(
        'staff-members',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: profile.createJson(_venueId!),
      );
      final staffId = response is Map
          ? _staffValue(Map<String, dynamic>.from(response), ['id'])
          : null;
      if (staffId == null) {
        throw const ApiFailure(
          'The staff profile was created, but the response did not include its ID.',
        );
      }
      String? photoError;
      try {
        await _uploadPendingPhoto(staffId);
      } catch (error) {
        photoError = error.toString();
      }
      try {
        await hospitalityApi.postJson(
          'auth/users',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {'email': _email.text.trim(), 'staffMemberId': staffId},
        );
      } on ApiFailure catch (error) {
        if (!mounted) return;
        Navigator.pop(
          context,
          _StaffSaveResult(
            saved: true,
            message:
                'Staff profile created, but the invitation could not be '
                'sent. Finish setup from User Access: ${error.message}'
                '${photoError == null ? '' : ' Photo upload failed: $photoError'}',
          ),
        );
        return;
      } catch (error) {
        if (!mounted) return;
        Navigator.pop(
          context,
          _StaffSaveResult(
            saved: true,
            message:
                'Staff profile created, but the invitation could not be '
                'sent. Finish setup from User Access: $error'
                '${photoError == null ? '' : ' Photo upload failed: $photoError'}',
          ),
        );
        return;
      }
      if (!mounted) return;
      Navigator.pop(
        context,
        _StaffSaveResult(
          saved: true,
          message: photoError == null
              ? 'Staff profile created and invitation sent.'
              : 'Staff profile created and invitation sent, but the photo '
                    'could not be uploaded: $photoError',
        ),
      );
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not save staff profile: $error');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_editing ? 'Edit staff profile' : 'Add staff member'),
    ),
    body: Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(MobileSpacing.sectionTop),
        children: [
          Column(
            children: [
              _photoPreview(),
              const SizedBox(height: MobileSpacing.xs),
              OutlinedButton.icon(
                onPressed: _uploadingPhoto || _saving ? null : _choosePhoto,
                icon: _uploadingPhoto
                    ? const SizedBox(
                        width: MobileSpacing.sectionTop,
                        height: MobileSpacing.sectionTop,
                        child: CircularProgressIndicator(
                          strokeWidth: MobileLayout.progressStrokeWidth,
                        ),
                      )
                    : const Icon(Icons.camera_alt_outlined),
                label: Text(
                  _uploadingPhoto
                      ? 'Preparing photo…'
                      : _pendingPhoto != null || _photoUrl != null
                      ? 'Change photo'
                      : 'Add profile photo',
                ),
              ),
            ],
          ),
          const SizedBox(height: MobileSpacing.sm),
          TextFormField(
            controller: _firstName,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'First name'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Enter a first name.'
                : null,
          ),
          const SizedBox(height: MobileSpacing.sm),
          TextFormField(
            controller: _lastName,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Last name'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Enter a last name.'
                : null,
          ),
          const SizedBox(height: MobileSpacing.sm),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Email'),
            validator: (value) {
              final email = value?.trim() ?? '';
              if (email.isEmpty) return 'Enter an email address.';
              if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
                return 'Enter a valid email address.';
              }
              return null;
            },
          ),
          const SizedBox(height: MobileSpacing.sm),
          TextFormField(
            controller: _positionTitle,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Position title'),
          ),
          if (!_editing) ...[
            const SizedBox(height: MobileSpacing.sm),
            DropdownButtonFormField<String>(
              initialValue: _venueId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Venue'),
              items: [
                for (final venue in widget.venues)
                  if (_staffValue(venue, ['id', 'venueId']) case final id?)
                    DropdownMenuItem(
                      value: id,
                      child: Text(
                        _staffValue(venue, ['name', 'displayName']) ?? 'Venue',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
              ],
              onChanged: (value) => setState(() => _venueId = value),
              validator: (value) => value == null ? 'Choose a venue.' : null,
            ),
          ],
          const SizedBox(height: MobileSpacing.sm),
          DropdownButtonFormField<String>(
            initialValue: _employmentType,
            decoration: const InputDecoration(labelText: 'Employment type'),
            items: const [
              DropdownMenuItem(value: 'FullTime', child: Text('Full time')),
              DropdownMenuItem(value: 'PartTime', child: Text('Part time')),
              DropdownMenuItem(value: 'Seasonal', child: Text('Seasonal')),
              DropdownMenuItem(value: 'Contractor', child: Text('Contractor')),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _employmentType = value);
            },
          ),
          const SizedBox(height: MobileSpacing.sm),
          OutlinedButton.icon(
            onPressed: _chooseHireDate,
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(
              _hireDate == null
                  ? 'Add hire date (optional)'
                  : 'Hire date · ${_staffDateOnly(_hireDate!)}',
            ),
          ),
          const SizedBox(height: MobileSpacing.lg),
          Text(
            'Operational roles',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.xxs),
          const Text(
            'Choose the roles this person performs at the venue.',
            style: TextStyle(color: MobilePalette.mutedText),
          ),
          const SizedBox(height: MobileSpacing.xs),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _roles,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(MobileSpacing.sm),
                  child: LinearProgressIndicator(),
                );
              }
              if (snapshot.hasError) {
                return _StaffInlineError(
                  'Could not load operational roles: ${snapshot.error}',
                );
              }
              final roles = snapshot.data ?? [];
              if (roles.isEmpty) {
                return const Text('No operational roles are configured.');
              }
              return Wrap(
                spacing: MobileSpacing.xs,
                runSpacing: MobileSpacing.xxs,
                children: [
                  for (final role in roles)
                    if (_staffValue(role, ['id']) case final id?)
                      FilterChip(
                        label: Text(_staffValue(role, ['name']) ?? 'Role'),
                        selected: _selectedRoleIds.contains(id),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            _selectedRoleIds.add(id);
                          } else {
                            _selectedRoleIds.remove(id);
                          }
                        }),
                      ),
                ],
              );
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: MobileSpacing.sm),
            _StaffInlineError(_error!),
          ],
        ],
      ),
    ),
    bottomNavigationBar: SafeArea(
      minimum: const EdgeInsets.fromLTRB(
        MobileSpacing.sectionTop,
        MobileSpacing.xs,
        MobileSpacing.sectionTop,
        MobileSpacing.sm,
      ),
      child: FilledButton.icon(
        onPressed: _saving ? null : _save,
        icon: _saving
            ? const SizedBox(
                width: MobileSpacing.sectionTop,
                height: MobileSpacing.sectionTop,
                child: CircularProgressIndicator(
                  strokeWidth: MobileLayout.progressStrokeWidth,
                ),
              )
            : const Icon(Icons.save_outlined),
        label: Text(_saving ? 'Saving…' : 'Save staff profile'),
      ),
    ),
  );
}

String _staffStatusLabel(String status) => switch (status) {
  'OnLeave' => 'On leave',
  _ => status,
};

String _staffEmploymentTypeLabel(String employmentType) =>
    switch (employmentType) {
      'FullTime' => 'Full time',
      'PartTime' => 'Part time',
      _ => employmentType,
    };

String _staffDateOnly(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

String? _staffValue(dynamic row, List<String> keys) {
  if (row is! Map) return null;
  for (final key in keys) {
    final value = row[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }
  }
  return null;
}

void _showStaffMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class _StaffScrollableMessage extends StatelessWidget {
  const _StaffScrollableMessage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    children: [
      SizedBox(
        height: MobileLayout.largePanelHeight,
        child: Center(child: child),
      ),
    ],
  );
}

class _StaffErrorPanel extends StatelessWidget {
  const _StaffErrorPanel({
    required this.title,
    required this.detail,
    required this.onRetry,
  });

  final String title;
  final String detail;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(MobileSpacing.lg),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: MobileSpacing.xxsPlus),
        Text(detail, textAlign: TextAlign.center),
        const SizedBox(height: MobileSpacing.sm),
        FilledButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const Text('Try again'),
        ),
      ],
    ),
  );
}

class _StaffEmptyState extends StatelessWidget {
  const _StaffEmptyState({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(MobileSpacing.lg),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: MobileIconSize.emptyState,
          color: MobilePalette.mutedText,
        ),
        const SizedBox(height: MobileSpacing.buttonVertical),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: MobileSpacing.xxs),
        Text(detail, textAlign: TextAlign.center),
      ],
    ),
  );
}

class _StaffStatusChip extends StatelessWidget {
  const _StaffStatusChip(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Chip(
    visualDensity: VisualDensity.compact,
    label: Text(label),
    labelStyle: const TextStyle(fontSize: MobileTypography.bodySmall),
    side: const BorderSide(color: MobilePalette.neutralBorderStrong),
    backgroundColor: MobilePalette.neutralSurfaceSoft,
  );
}

class _StaffInlineError extends StatelessWidget {
  const _StaffInlineError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(MobileSpacing.sm),
    decoration: BoxDecoration(
      color: MobilePalette.errorSurfaceTint,
      border: Border.all(color: MobilePalette.errorBorderStrong),
      borderRadius: BorderRadius.circular(MobileRadius.tooltip),
    ),
    child: Text(
      message,
      style: const TextStyle(color: MobilePalette.deepErrorText),
    ),
  );
}
