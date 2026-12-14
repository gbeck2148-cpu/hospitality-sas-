import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class DiningSectionsScreen extends StatefulWidget {
  const DiningSectionsScreen({
    super.key,
    required this.session,
    required this.venueId,
    this.api,
  });

  final MobileSession session;
  final String venueId;
  final HospitalityApi? api;

  @override
  State<DiningSectionsScreen> createState() => _DiningSectionsScreenState();
}

class _DiningSectionsScreenState extends State<DiningSectionsScreen> {
  List<Map<String, dynamic>> _sections = [];
  List<Map<String, dynamic>> _staff = [];
  List<Map<String, dynamic>> _assignments = [];
  String? _selectedSectionId;
  String? _selectedStaffId;
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  bool _loading = true;
  bool _saving = false;
  String? _error;
  late final HospitalityApi _api;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? hospitalityApi;
    _load();
  }

  String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String _value(Map<String, dynamic> row, String key) =>
      row[key]?.toString() ?? '';

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _api.getRows(
          'dining-tables/sections',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': widget.venueId},
        ),
        _api.getRows(
          'staff-members',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {
            'venueId': widget.venueId,
            'status': 'Active',
            'page': '1',
            'pageSize': '100',
          },
        ),
        _api.getRows(
          'dining-tables/sections/assignments',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': widget.venueId, 'date': _dateOnly(_date)},
        ),
      ]);
      if (!mounted) return;
      final sections = results[0];
      final staff = results[1];
      setState(() {
        _sections = sections;
        _staff = staff;
        _assignments = results[2];
        _selectedSectionId =
            _sections.any(
              (section) => _value(section, 'id') == _selectedSectionId,
            )
            ? _selectedSectionId
            : null;
        _selectedStaffId =
            _staff.any((member) => _value(member, 'id') == _selectedStaffId)
            ? _selectedStaffId
            : null;
        _loading = false;
      });
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not load dining sections: $error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _editSection({Map<String, dynamic>? section}) async {
    var sectionName = section == null ? '' : _value(section, 'name');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(section == null ? 'Add a section' : 'Rename section'),
        content: TextFormField(
          initialValue: sectionName,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Section name'),
          onChanged: (value) => sectionName = value,
          onFieldSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, sectionName.trim()),
            child: Text(section == null ? 'Create section' : 'Save name'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (section == null) {
        await _api.postJson(
          'dining-tables/sections',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {'venueId': widget.venueId, 'name': name},
        );
      } else {
        await _api.putJson(
          'dining-tables/sections/${_value(section, 'id')}',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {'name': name},
        );
      }
      await _load();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not save section: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteSection(Map<String, dynamic> section) async {
    final name = _value(section, 'name');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete section?'),
        content: Text(
          '“$name” will be removed. Tables in this section will remain, but become unassigned.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep section'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _api.deleteJson(
        'dining-tables/sections/${_value(section, 'id')}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      await _load();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not delete section: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _chooseDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: MobileDateBounds.earliest(),
      lastDate: MobileDateBounds.latest(),
    );
    if (date == null) return;
    setState(() => _date = DateUtils.dateOnly(date));
    await _load();
  }

  Future<void> _assignServer() async {
    final sectionId = _selectedSectionId;
    final staffId = _selectedStaffId;
    if (sectionId == null || staffId == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _api.postJson(
        'dining-tables/sections/$sectionId/assignments',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'staffMemberId': staffId, 'assignedDate': _dateOnly(_date)},
      );
      await _load();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not assign server: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Dining sections'),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Sections'),
            Tab(text: 'Server coverage'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh sections and coverage',
            onPressed: _loading || _saving ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(children: [_buildSections(), _buildCoverage()]),
    ),
  );

  Widget _buildSections() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.sectionTop),
    children: [
      Text(
        'Organize the floor',
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: MobileSpacing.xs),
      const Text(
        'Create named areas and keep table assignments understandable.',
      ),
      const SizedBox(height: MobileSpacing.md),
      if (_error != null) _ErrorMessage(_error!),
      if (_sections.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: MobileSpacing.xxlCompact),
          child: Center(
            child: Text('No dining sections yet. Add the first one.'),
          ),
        ),
      for (final section in _sections)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.grid_view_outlined),
          title: Text(_value(section, 'name')),
          subtitle: Text(
            '${_assignments.where((item) => item['diningSectionId'] == section['id']).length} servers assigned on ${_dateOnly(_date)}',
          ),
          trailing: PopupMenuButton<String>(
            tooltip: 'Section actions',
            onSelected: (action) {
              if (action == 'rename') _editSection(section: section);
              if (action == 'delete') _deleteSection(section);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('Rename')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ),
      const SizedBox(height: MobileSpacing.md),
      FilledButton.icon(
        onPressed: _saving ? null : () => _editSection(),
        icon: const Icon(Icons.add),
        label: const Text('Add dining section'),
      ),
    ],
  );

  Widget _buildCoverage() {
    final selectedSection =
        _sections.any((section) => _value(section, 'id') == _selectedSectionId)
        ? _selectedSectionId
        : null;
    final selectedStaff =
        _staff.any((member) => _value(member, 'id') == _selectedStaffId)
        ? _selectedStaffId
        : null;
    return ListView(
      padding: const EdgeInsets.all(MobileSpacing.sectionTop),
      children: [
        Text(
          'Server coverage',
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: MobileSpacing.xs),
        const Text(
          'Assignments are for one date. Assigning the same section again replaces its current server.',
        ),
        const SizedBox(height: MobileSpacing.sectionTop),
        OutlinedButton.icon(
          onPressed: _chooseDate,
          icon: const Icon(Icons.calendar_today_outlined),
          label: Text(_dateOnly(_date)),
        ),
        const SizedBox(height: MobileSpacing.fieldInset),
        DropdownButtonFormField<String>(
          initialValue: selectedSection,
          decoration: const InputDecoration(labelText: 'Dining section'),
          items: _sections
              .map(
                (section) => DropdownMenuItem(
                  value: _value(section, 'id'),
                  child: Text(_value(section, 'name')),
                ),
              )
              .toList(),
          onChanged: (value) => setState(() => _selectedSectionId = value),
        ),
        const SizedBox(height: MobileSpacing.fieldInset),
        DropdownButtonFormField<String>(
          initialValue: selectedStaff,
          decoration: const InputDecoration(labelText: 'Active staff member'),
          items: _staff
              .map(
                (member) => DropdownMenuItem(
                  value: _value(member, 'id'),
                  child: Text(
                    '${_value(member, 'firstName')} ${_value(member, 'lastName')}',
                  ),
                ),
              )
              .toList(),
          onChanged: (value) => setState(() => _selectedStaffId = value),
        ),
        const SizedBox(height: MobileSpacing.md),
        FilledButton.icon(
          onPressed:
              _saving || _selectedSectionId == null || _selectedStaffId == null
              ? null
              : _assignServer,
          icon: const Icon(Icons.assignment_ind_outlined),
          label: const Text('Assign server'),
        ),
        if (_error != null) _ErrorMessage(_error!),
        const SizedBox(height: MobileSpacing.lgPlus),
        Text(
          'Coverage for ${_dateOnly(_date)}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (_assignments.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: MobileSpacing.lg),
            child: Text('No server assignments for this date.'),
          )
        else
          for (final assignment in _assignments)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_outline),
              title: Text(_value(assignment, 'staffName')),
              subtitle: Text(_value(assignment, 'sectionName')),
            ),
        if (_sections.isEmpty || _staff.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: MobileSpacing.fieldInset),
            child: Text(
              _sections.isEmpty
                  ? 'Create a dining section before assigning coverage.'
                  : 'Add active staff members to this venue before assigning coverage.',
            ),
          ),
      ],
    );
  }
}

class _ErrorMessage extends StatelessWidget {
  const _ErrorMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.sm),
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
