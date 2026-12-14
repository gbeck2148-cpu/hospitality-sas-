import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

class AutomationsScreen extends StatefulWidget {
  const AutomationsScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<AutomationsScreen> createState() => _AutomationsScreenState();
}

class _AutomationsScreenState extends State<AutomationsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<Map<String, dynamic>> _agents = [];
  List<Map<String, dynamic>> _tasks = [];
  List<Map<String, dynamic>> _proposals = [];
  List<Map<String, dynamic>> _controls = [];
  List<Map<String, dynamic>> _issues = [];
  List<Map<String, dynamic>> _suggestions = [];
  List<Map<String, dynamic>> _venues = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _notice;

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
          'automations',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'automations/tasks',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'automations/proposals',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'automations/controls',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'automations/issues',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'automations/suggestions',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'automations/recipients',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'venues',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _agents = responses[0] as List<Map<String, dynamic>>;
        _tasks = responses[1] as List<Map<String, dynamic>>;
        _proposals = responses[2] as List<Map<String, dynamic>>;
        _controls = responses[3] as List<Map<String, dynamic>>;
        _issues = responses[4] as List<Map<String, dynamic>>;
        _suggestions = responses[5] as List<Map<String, dynamic>>;
        _venues = responses[7] as List<Map<String, dynamic>>;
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

  Future<void> _setAgentEnabled(
    Map<String, dynamic> agent, {
    required bool enabled,
  }) async {
    final id = _string(agent, 'id');
    if (id == null || _saving) return;
    await _runAction(
      () => hospitalityApi.patchJson(
        'automations/$id/enabled',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'isEnabled': enabled},
      ),
      enabled ? 'Automation enabled.' : 'Automation disabled.',
    );
  }

  Future<void> _runAgent(Map<String, dynamic> agent) async {
    final id = _string(agent, 'id');
    if (id == null || _saving) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'automations/$id/run',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      'Automation run started.',
    );
  }

  Future<void> _deleteAgent(Map<String, dynamic> agent) async {
    final id = _string(agent, 'id');
    if (id == null || _saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete automation?'),
        content: Text(_string(agent, 'name') ?? 'This automation'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _runAction(
      () => hospitalityApi.deleteJson(
        'automations/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      ),
      'Automation deleted.',
    );
  }

  Future<void> _createAgent() async {
    final nameController = TextEditingController();
    final titleController = TextEditingController();
    final descriptionController = TextEditingController();
    String? triggerType;
    String? actionType;
    String? venueId;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create automation'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'Automation name',
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: triggerType,
                  decoration: const InputDecoration(labelText: 'Trigger'),
                  items: const [
                    DropdownMenuItem(value: 'Manual', child: Text('Manual')),
                    DropdownMenuItem(value: 'Event', child: Text('Event')),
                    DropdownMenuItem(
                      value: 'Scheduled',
                      child: Text('Scheduled'),
                    ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => triggerType = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: actionType,
                  decoration: const InputDecoration(labelText: 'Action'),
                  items: const [
                    DropdownMenuItem(
                      value: 'MonitorOrders',
                      child: Text('Create order follow-up tasks'),
                    ),
                    DropdownMenuItem(
                      value: 'DraftSupplierOrders',
                      child: Text('Prepare supplier-order drafts'),
                    ),
                    DropdownMenuItem(
                      value: 'AdjustInventory',
                      child: Text('Request inventory adjustment'),
                    ),
                    DropdownMenuItem(
                      value: 'AssignTask',
                      child: Text('Assign custom task'),
                    ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => actionType = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: venueId,
                  decoration: const InputDecoration(labelText: 'Property'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Tenant-wide'),
                    ),
                    for (final venue in _venues)
                      if (_string(venue, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(_string(venue, 'name') ?? 'Property'),
                        ),
                  ],
                  onChanged: (value) => setDialogState(() => venueId = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'Task title'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: descriptionController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Task description',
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
              onPressed:
                  nameController.text.trim().isEmpty ||
                      titleController.text.trim().isEmpty ||
                      triggerType == null ||
                      actionType == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    final name = nameController.text.trim();
    final taskTitle = titleController.text.trim();
    final taskDescription = descriptionController.text.trim();
    nameController.dispose();
    titleController.dispose();
    descriptionController.dispose();
    if (result != true || !mounted) return;
    final selectedTriggerType = triggerType;
    final selectedActionType = actionType;
    if (selectedTriggerType == null || selectedActionType == null) {
      setState(() => _error = 'Choose a trigger and an action.');
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'automations',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'name': name,
          'triggerType': selectedTriggerType,
          'eventType': selectedTriggerType == 'Event' ? 'Order.Placed' : null,
          'scheduleIntervalMinutes': selectedTriggerType == 'Scheduled'
              ? 60
              : null,
          'actionType': selectedActionType,
          'venueId': venueId,
          'inventoryItemId': null,
          'quantityDelta': null,
          'notes': null,
          'taskTitle': taskTitle,
          'taskDescription': taskDescription,
          'recipientUserIds': <String>[],
        },
      ),
      'Automation created.',
    );
  }

  Future<void> _completeTask(Map<String, dynamic> task) async {
    final id = _string(task, 'id');
    if (id == null || _saving) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'automations/tasks/$id/complete',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      'Task completed.',
    );
  }

  Future<void> _decideTask(
    Map<String, dynamic> task, {
    required bool approve,
  }) async {
    final id = _string(task, 'id');
    if (id == null || _saving) return;
    final controller = TextEditingController();
    final comment = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(approve ? 'Approve task' : 'Reject task'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Decision comment',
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
            child: Text(approve ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (comment == null || !mounted) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'automations/tasks/$id/${approve ? 'approve' : 'reject'}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'comment': comment},
      ),
      approve ? 'Task approved.' : 'Task rejected.',
    );
  }

  Future<void> _submitFeedback(Map<String, dynamic> task) async {
    final id = _string(task, 'id');
    if (id == null || _saving) return;
    String? category;
    final notesController = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Task feedback'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: category,
                decoration: const InputDecoration(labelText: 'Feedback'),
                items: const [
                  DropdownMenuItem(value: 'Helpful', child: Text('Helpful')),
                  DropdownMenuItem(
                    value: 'IncorrectTrigger',
                    child: Text('Wrong trigger'),
                  ),
                  DropdownMenuItem(
                    value: 'Duplicate',
                    child: Text('Duplicate'),
                  ),
                  DropdownMenuItem(
                    value: 'MissingContext',
                    child: Text('Missing context'),
                  ),
                  DropdownMenuItem(
                    value: 'NotUseful',
                    child: Text('Not useful'),
                  ),
                  DropdownMenuItem(value: 'Other', child: Text('Other')),
                ],
                onChanged: (value) => setDialogState(() => category = value),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextField(
                controller: notesController,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Optional note'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: category == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Save feedback'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) {
      notesController.dispose();
      return;
    }
    final selectedCategory = category;
    if (selectedCategory == null) {
      notesController.dispose();
      setState(() => _error = 'Choose a feedback category.');
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'automations/tasks/$id/feedback',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'category': selectedCategory,
          'notes': notesController.text.trim(),
        },
      ),
      'Feedback saved.',
    );
    notesController.dispose();
  }

  Future<void> _decideProposal(
    Map<String, dynamic> proposal, {
    required bool approve,
  }) async {
    final id = _string(proposal, 'id');
    if (id == null || _saving) return;
    final controller = TextEditingController();
    final comment = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(approve ? 'Approve proposal' : 'Reject proposal'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Decision comment',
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
            child: Text(approve ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (comment == null || !mounted) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'automations/proposals/$id/${approve ? 'approve' : 'reject'}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'comment': comment},
      ),
      approve ? 'Proposal approved.' : 'Proposal rejected.',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Automations'),
      actions: [
        IconButton(
          tooltip: 'Refresh automations',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
      bottom: TabBar(
        controller: _tabs,
        isScrollable: true,
        tabs: const [
          Tab(text: 'Agents'),
          Tab(text: 'Tasks'),
          Tab(text: 'Proposals'),
          Tab(text: 'Issues'),
        ],
      ),
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _loading || _saving ? null : _createAgent,
      icon: const Icon(Icons.add),
      label: const Text('Create agent'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _AutomationError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: TabBarView(
              controller: _tabs,
              children: [
                _buildAgents(),
                _buildTasks(),
                _buildProposals(),
                _buildIssues(),
              ],
            ),
          ),
  );

  Widget _buildAgents() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_notice != null) _AutomationBanner(message: _notice!, error: false),
      if (_controls.isNotEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(MobileSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Agent controls',
                  style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: MobileSpacing.xxsPlus),
                for (final control in _controls)
                  Text(
                    '${_string(control, 'agentType') ?? 'Agent'} · '
                    '${control['isEnabled'] == true ? 'Enabled' : 'Disabled'} · '
                    '${control['dryRun'] == true ? 'Dry run' : 'Live'} · '
                    '${control['maxRunsPerHour'] ?? 0} runs/hour',
                  ),
              ],
            ),
          ),
        ),
      const SizedBox(height: MobileSpacing.buttonVertical),
      if (_agents.isEmpty)
        const _AutomationEmpty(
          title: 'No automation agents',
          detail: 'Create an agent to assign tasks or respond to triggers.',
        )
      else
        for (final agent in _agents) ...[
          Card(
            child: ExpansionTile(
              leading: Icon(
                agent['isEnabled'] == true
                    ? Icons.smart_toy_outlined
                    : Icons.smart_toy,
                color: agent['isEnabled'] == true
                    ? teal
                    : MobilePalette.mutedText,
              ),
              title: Text(
                _string(agent, 'name') ?? 'Automation',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_string(agent, 'triggerType') ?? 'Trigger unavailable'} · '
                '${_string(agent, 'actionType') ?? 'Action unavailable'}',
              ),
              childrenPadding: const EdgeInsets.fromLTRB(
                MobileSpacing.md,
                0,
                MobileSpacing.md,
                MobileSpacing.fieldInset,
              ),
              children: [
                _AutomationSummary(
                  label: 'Status',
                  value: agent['isEnabled'] == true ? 'Enabled' : 'Disabled',
                ),
                _AutomationSummary(
                  label: 'Task',
                  value: _string(agent, 'taskTitle') ?? 'No title',
                ),
                if (_string(agent, 'taskDescription') case final String detail
                    when detail.isNotEmpty)
                  _AutomationSummary(label: 'Description', value: detail),
                const SizedBox(height: MobileSpacing.xs),
                Wrap(
                  spacing: MobileSpacing.xs,
                  children: [
                    OutlinedButton(
                      onPressed: _saving ? null : () => _runAgent(agent),
                      child: const Text('Run'),
                    ),
                    FilledButton(
                      onPressed: _saving
                          ? null
                          : () => _setAgentEnabled(
                              agent,
                              enabled: agent['isEnabled'] != true,
                            ),
                      child: Text(
                        agent['isEnabled'] == true ? 'Disable' : 'Enable',
                      ),
                    ),
                    TextButton(
                      onPressed: _saving ? null : () => _deleteAgent(agent),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildTasks() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_suggestions.isNotEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(MobileSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Improvement suggestions',
                  style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
                ),
                for (final suggestion in _suggestions)
                  Text(
                    '• ${_string(suggestion, 'suggestion') ?? 'Suggestion'}',
                  ),
              ],
            ),
          ),
        ),
      const SizedBox(height: MobileSpacing.buttonVertical),
      if (_tasks.isEmpty)
        const _AutomationEmpty(
          title: 'No automation tasks',
          detail: 'Tasks created by automation agents will appear here.',
        )
      else
        for (final task in _tasks) ...[
          Card(
            child: ExpansionTile(
              title: Text(
                _string(task, 'title') ?? 'Task',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_string(task, 'status') ?? 'Unknown'} · '
                '${_string(task, 'taskType') ?? 'Task'}',
              ),
              childrenPadding: const EdgeInsets.fromLTRB(
                MobileSpacing.md,
                0,
                MobileSpacing.md,
                MobileSpacing.fieldInset,
              ),
              children: [
                _AutomationSummary(
                  label: 'Agent',
                  value: _string(task, 'agentName') ?? 'Unavailable',
                ),
                _AutomationSummary(
                  label: 'Description',
                  value: _string(task, 'description') ?? 'No description',
                ),
                const SizedBox(height: MobileSpacing.xs),
                Wrap(
                  spacing: MobileSpacing.xs,
                  children: [
                    if (_string(task, 'status') == 'Pending' ||
                        _string(task, 'status') == 'Open')
                      OutlinedButton(
                        onPressed: _saving ? null : () => _completeTask(task),
                        child: const Text('Complete'),
                      ),
                    if (_string(task, 'status') == 'AwaitingApproval' ||
                        _string(task, 'status') == 'PendingApproval')
                      OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => _decideTask(task, approve: true),
                        child: const Text('Approve'),
                      ),
                    if (_string(task, 'status') == 'AwaitingApproval' ||
                        _string(task, 'status') == 'PendingApproval')
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => _decideTask(task, approve: false),
                        child: const Text('Reject'),
                      ),
                    TextButton(
                      onPressed: _saving ? null : () => _submitFeedback(task),
                      child: const Text('Feedback'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildProposals() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_proposals.isEmpty)
        const _AutomationEmpty(
          title: 'No proposals',
          detail: 'Approved consequential actions will appear here.',
        )
      else
        for (final proposal in _proposals) ...[
          Card(
            child: ExpansionTile(
              title: Text(
                _string(proposal, 'proposalType') ?? 'Proposal',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_string(proposal, 'status') ?? 'Unknown'} · '
                '${_string(proposal, 'riskLevel') ?? 'Risk unavailable'}',
              ),
              childrenPadding: const EdgeInsets.fromLTRB(
                MobileSpacing.md,
                0,
                MobileSpacing.md,
                MobileSpacing.fieldInset,
              ),
              children: [
                _AutomationSummary(
                  label: 'Target',
                  value:
                      '${_string(proposal, 'targetType') ?? 'Unknown'} · '
                      '${_string(proposal, 'targetId') ?? 'No target'}',
                ),
                if (_string(proposal, 'explanationJson')
                    case final String explanation when explanation.isNotEmpty)
                  _AutomationSummary(label: 'Explanation', value: explanation),
                const SizedBox(height: MobileSpacing.xs),
                if (_string(proposal, 'status') == 'PendingApproval')
                  Wrap(
                    spacing: MobileSpacing.xs,
                    children: [
                      OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => _decideProposal(proposal, approve: true),
                        child: const Text('Approve'),
                      ),
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => _decideProposal(proposal, approve: false),
                        child: const Text('Reject'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildIssues() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_issues.isEmpty)
        const _AutomationEmpty(
          title: 'No open issues',
          detail: 'Automation detection issues will appear here.',
        )
      else
        for (final issue in _issues) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(MobileSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _string(issue, 'issueType') ?? 'Automation issue',
                    style: const TextStyle(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: MobileSpacing.xxs),
                  Text(
                    '${_string(issue, 'riskLevel') ?? 'Risk unavailable'} · '
                    '${_string(issue, 'status') ?? 'Open'}',
                  ),
                  const SizedBox(height: MobileSpacing.xxsPlus),
                  Text(
                    _string(issue, 'explanation') ??
                        'No explanation available.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );
}

class _AutomationSummary extends StatelessWidget {
  const _AutomationSummary({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MobileSummaryRow(
    label: label,
    value: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
  );
}

class _AutomationBanner extends StatelessWidget {
  const _AutomationBanner({required this.message, required this.error});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: MobileSpacing.buttonVertical),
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

class _AutomationEmpty extends StatelessWidget {
  const _AutomationEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.smart_toy_outlined,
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

class _AutomationError extends StatelessWidget {
  const _AutomationError({required this.message, required this.onRetry});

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
