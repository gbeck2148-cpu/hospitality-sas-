import { useState, type FormEvent } from 'react';
import {
  Bot, Check, Clock3, Lightbulb, Pencil, Play, Power, RefreshCw,
  ShieldAlert, Trash2, X,
} from 'lucide-react';
import {
  automationsApi,
  inventoryApi,
  venuesApi,
  type AutomationAgentDto,
  type AutomationAgentRequest,
  type AutomationTaskFeedbackRequest,
  type AutomationTaskDto,
} from '../../lib/services';
import { useApi } from '../../hooks/useApi';
import {
  confirmAction, EmptyState, ErrorBanner, LoadingSpinner, Modal, showError,
} from '../../components/shared';

type AgentFormValues = {
  name: string;
  triggerType: 'Event' | 'Scheduled' | 'Manual';
  eventType: string;
  scheduleIntervalMinutes: string;
  actionType: string;
  venueId: string;
  inventoryItemId: string;
  quantityDelta: string;
  notes: string;
  taskTitle: string;
  taskDescription: string;
  recipientUserIds: string[];
};

const ACTION_OPTIONS = [
  { value: 'MonitorOrders', label: 'Create order follow-up tasks' },
  { value: 'DraftSupplierOrders', label: 'Prepare supplier-order drafts' },
  { value: 'AdjustInventory', label: 'Request an inventory adjustment' },
  { value: 'AssignTask', label: 'Assign a custom task' },
];

const EMPTY_FORM: AgentFormValues = {
  name: '',
  triggerType: 'Event',
  eventType: 'Order.Placed',
  scheduleIntervalMinutes: '60',
  actionType: 'MonitorOrders',
  venueId: '',
  inventoryItemId: '',
  quantityDelta: '',
  notes: '',
  taskTitle: '',
  taskDescription: '',
  recipientUserIds: [],
};

const formatDate = (value: string) =>
  new Intl.DateTimeFormat(undefined, { dateStyle: 'medium', timeStyle: 'short' }).format(new Date(value));

const actionLabel = (action: string) =>
  ACTION_OPTIONS.find(option => option.value === action)?.label ?? action;

const feedbackLabel = (category: string) => ({
  IncorrectTrigger: 'wrong trigger',
  Duplicate: 'duplicate',
  MissingContext: 'missing context',
  NotUseful: 'not useful',
}[category] ?? category);

const triggerLabel = (agent: AutomationAgentDto) => {
  if (agent.triggerType === 'Scheduled')
    return `Every ${agent.scheduleIntervalMinutes} minutes`;
  if (agent.triggerType === 'Event')
    return agent.eventType === 'Order.Placed' ? 'When an order is placed' : 'When inventory is low';
  return 'Manual';
};

function taskKind(task: AutomationTaskDto) {
  if (task.taskType === 'SupplierOrderDraft') return 'Supplier-order draft';
  if (task.taskType === 'InventoryAdjustment') return 'Inventory adjustment';
  return 'Assigned task';
}

function TaskFeedback({
  task,
  onSubmit,
}: {
  task: AutomationTaskDto;
  onSubmit: (
    taskId: string,
    category: AutomationTaskFeedbackRequest['category'],
    notes: string,
  ) => Promise<boolean>;
}) {
  const [category, setCategory] = useState<AutomationTaskFeedbackRequest['category']>(
    (task.feedbackCategory as AutomationTaskFeedbackRequest['category'] | null) ?? 'Helpful',
  );
  const [notes, setNotes] = useState(task.feedbackNotes ?? '');
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState(!!task.feedbackCategory);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setSaving(true);
    const success = await onSubmit(task.id, category, notes);
    setSaving(false);
    setSaved(success);
  }

  return (
    <form onSubmit={event => void submit(event)} className="mt-4 border-t border-gray-200 pt-3">
      <div className="grid gap-2 sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_auto] sm:items-end">
        <label className="block text-xs font-medium text-gray-700">
          Was this suggestion useful?
          <select
            value={category}
            onChange={event => {
              setCategory(event.target.value as AutomationTaskFeedbackRequest['category']);
              setSaved(false);
            }}
            className="input-field mt-1 w-full text-sm"
          >
            <option value="Helpful">Helpful</option>
            <option value="IncorrectTrigger">Wrong trigger</option>
            <option value="Duplicate">Duplicate</option>
            <option value="MissingContext">Needs more context</option>
            <option value="NotUseful">Not useful</option>
            <option value="Other">Other</option>
          </select>
        </label>
        <label className="block text-xs font-medium text-gray-700">
          Optional note
          <input
            value={notes}
            maxLength={500}
            onChange={event => {
              setNotes(event.target.value);
              setSaved(false);
            }}
            className="input-field mt-1 w-full text-sm"
            placeholder="What should be improved?"
          />
        </label>
        <button
          type="submit"
          disabled={saving}
          className="inline-flex min-h-[var(--control-min-size)] items-center justify-center rounded-lg border border-gray-300 bg-white px-3 text-sm font-medium text-gray-700 transition-colors hover:bg-gray-50 disabled:opacity-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-600 focus-visible:ring-offset-2"
        >
          {saving ? 'Saving...' : saved ? 'Update feedback' : 'Send feedback'}
        </button>
      </div>
      <p className="mt-1 text-xs text-gray-600" aria-live="polite">
        {saved ? 'Your feedback is saved and may contribute to a review suggestion.' : 'Feedback is stored for your tenant; rules are never changed automatically.'}
      </p>
    </form>
  );
}

export function AutomationsPage() {
  const agents = useApi(() => automationsApi.listAgents());
  const tasks = useApi(() => automationsApi.listTasks());
  const suggestions = useApi(() => automationsApi.listSuggestions());
  const recipients = useApi(() => automationsApi.listRecipients());
  const venues = useApi(() => venuesApi.list());
  const [dialogOpen, setDialogOpen] = useState(false);
  const [editingAgent, setEditingAgent] = useState<AutomationAgentDto | null>(null);
  const [form, setForm] = useState<AgentFormValues>(EMPTY_FORM);
  const [formError, setFormError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [notice, setNotice] = useState('');
  const [historyAgentId, setHistoryAgentId] = useState<string | null>(null);
  const runs = useApi(
    () => automationsApi.listRuns(historyAgentId!),
    [historyAgentId],
    historyAgentId !== null,
  );
  const inventory = useApi(
    () => inventoryApi.list({ venueId: form.venueId, pageSize: 200 }),
    [form.venueId],
    dialogOpen && form.actionType === 'AdjustInventory' && form.venueId !== '',
  );

  const agentItems = agents.data ?? [];
  const taskItems = tasks.data ?? [];
  const approvals = taskItems.filter(task => task.status === 'AwaitingApproval');
  const assignedTasks = taskItems.filter(task => task.status === 'Open' && task.isAssignedToCaller);
  const availableActions = ACTION_OPTIONS.filter(option =>
    form.triggerType === 'Manual' || option.value !== 'AdjustInventory');

  function openCreateDialog() {
    setEditingAgent(null);
    setForm(EMPTY_FORM);
    setFormError(null);
    setDialogOpen(true);
  }

  function openEditDialog(agent: AutomationAgentDto) {
    setEditingAgent(agent);
    setForm({
      name: agent.name,
      triggerType: agent.triggerType as AgentFormValues['triggerType'],
      eventType: agent.eventType ?? 'Order.Placed',
      scheduleIntervalMinutes: String(agent.scheduleIntervalMinutes ?? 60),
      actionType: agent.actionType,
      venueId: agent.venueId ?? '',
      inventoryItemId: agent.inventoryItemId ?? '',
      quantityDelta: agent.quantityDelta === null ? '' : String(agent.quantityDelta),
      notes: agent.notes ?? '',
      taskTitle: agent.taskTitle,
      taskDescription: agent.taskDescription,
      recipientUserIds: agent.recipientUserIds,
    });
    setFormError(null);
    setDialogOpen(true);
  }

  function changeTriggerType(triggerType: AgentFormValues['triggerType']) {
    setForm(current => {
      const actionType = triggerType !== 'Manual' && current.actionType === 'AdjustInventory'
        ? 'MonitorOrders'
        : current.actionType;
      return {
        ...current,
        triggerType,
        actionType,
        eventType: actionType === 'DraftSupplierOrders' ? 'Inventory.LowStock' : 'Order.Placed',
      };
    });
  }

  function changeActionType(actionType: string) {
    setForm(current => ({
      ...current,
      actionType,
      eventType: actionType === 'DraftSupplierOrders' ? 'Inventory.LowStock' : 'Order.Placed',
      inventoryItemId: actionType === 'AdjustInventory' ? current.inventoryItemId : '',
      quantityDelta: actionType === 'AdjustInventory' ? current.quantityDelta : '',
    }));
  }

  async function saveAgent(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setFormError(null);
    if (!form.name.trim()) {
      setFormError('Enter a name for this automation.');
      return;
    }

    const interval = form.triggerType === 'Scheduled' ? Number(form.scheduleIntervalMinutes) : null;
    if (interval !== null && (!Number.isInteger(interval) || interval < 15 || interval > 10080)) {
      setFormError('Scheduled checks must be between 15 minutes and 7 days apart.');
      return;
    }
    if (form.actionType === 'DraftSupplierOrders' && !form.venueId) {
      setFormError('Select a venue for supplier-order suggestions.');
      return;
    }
    const quantityDelta = form.actionType === 'AdjustInventory' ? Number(form.quantityDelta) : null;
    if (form.actionType === 'AdjustInventory'
      && (!form.venueId || !form.inventoryItemId || !Number.isFinite(quantityDelta) || quantityDelta === 0)) {
      setFormError('Select a venue and inventory item, then enter a non-zero quantity change.');
      return;
    }
    if (form.actionType === 'AssignTask'
      && (!form.taskTitle.trim() || !form.taskDescription.trim())) {
      setFormError('Enter a title and description for assigned tasks.');
      return;
    }

    const request: AutomationAgentRequest = {
      name: form.name.trim(),
      triggerType: form.triggerType,
      eventType: form.triggerType === 'Event' ? form.eventType : null,
      scheduleIntervalMinutes: interval,
      actionType: form.actionType,
      venueId: form.venueId || null,
      inventoryItemId: form.actionType === 'AdjustInventory' ? form.inventoryItemId || null : null,
      quantityDelta,
      notes: form.notes.trim() || null,
      taskTitle: form.actionType === 'AssignTask' ? form.taskTitle.trim() : '',
      taskDescription: form.actionType === 'AssignTask' ? form.taskDescription.trim() : '',
      recipientUserIds: form.recipientUserIds,
    };

    setSaving(true);
    try {
      if (editingAgent) {
        await automationsApi.update(editingAgent.id, request);
        setNotice('Automation updated.');
      } else {
        await automationsApi.create(request);
        setNotice('Automation created.');
      }
      setDialogOpen(false);
      void agents.refresh();
    } catch (error) {
      setFormError(error instanceof Error ? error.message : 'Could not save this automation.');
    } finally {
      setSaving(false);
    }
  }

  async function runAgent(agent: AutomationAgentDto) {
    setBusyId(agent.id);
    setNotice('');
    try {
      await automationsApi.run(agent.id);
      setHistoryAgentId(agent.id);
      setNotice(`"${agent.name}" finished running. Review its latest run and active work.`);
      void Promise.all([agents.refresh(), tasks.refresh()]);
      if (historyAgentId === agent.id) void runs.refresh();
    } catch (error) {
      showError(error instanceof Error ? error.message : 'Could not run this automation.');
    } finally {
      setBusyId(null);
    }
  }

  async function toggleAgent(agent: AutomationAgentDto) {
    setBusyId(agent.id);
    setNotice('');
    try {
      await automationsApi.setEnabled(agent.id, !agent.isEnabled);
      setNotice(`"${agent.name}" ${agent.isEnabled ? 'paused' : 'enabled'}.`);
      void agents.refresh();
    } catch (error) {
      showError(error instanceof Error ? error.message : 'Could not update this automation.');
    } finally {
      setBusyId(null);
    }
  }

  async function deleteAgent(agent: AutomationAgentDto) {
    if (!await confirmAction(`Delete "${agent.name}"? Its run and task history will be retained.`)) return;
    setBusyId(agent.id);
    try {
      await automationsApi.delete(agent.id);
      setNotice(`"${agent.name}" was deleted.`);
      if (historyAgentId === agent.id) setHistoryAgentId(null);
      void agents.refresh();
    } catch (error) {
      showError(error instanceof Error ? error.message : 'Could not delete this automation.');
    } finally {
      setBusyId(null);
    }
  }

  async function handleTaskAction(task: AutomationTaskDto, action: 'approve' | 'reject' | 'complete') {
    setBusyId(task.id);
    setNotice('');
    try {
      if (action === 'approve') await automationsApi.approveTask(task.id);
      else if (action === 'reject') await automationsApi.rejectTask(task.id);
      else await automationsApi.completeTask(task.id);
      setNotice(action === 'approve' ? 'Action approved.' : action === 'reject' ? 'Request rejected.' : 'Task completed.');
      void Promise.all([tasks.refresh(), agents.refresh()]);
    } catch (error) {
      showError(error instanceof Error ? error.message : 'Could not update this task.');
    } finally {
      setBusyId(null);
    }
  }

  async function submitTaskFeedback(
    taskId: string,
    category: AutomationTaskFeedbackRequest['category'],
    notes: string,
  ) {
    try {
      await automationsApi.submitFeedback(taskId, { category, notes });
      setNotice('Feedback saved. Any improvement suggestion will require a human to review and edit the agent.');
      void Promise.all([tasks.refresh(), suggestions.refresh()]);
      return true;
    } catch (error) {
      showError(error instanceof Error ? error.message : 'Could not save your feedback.');
      return false;
    }
  }

  if (agents.loading && !agents.data) return <LoadingSpinner message="Loading automations..." />;

  return (
    <div className="mx-auto max-w-screen-2xl space-y-6">
      <header className="flex flex-col gap-4 sm:flex-row sm:items-end sm:justify-between">
        <div>
          <h1 className="text-2xl font-semibold tracking-tight text-gray-900">Automations</h1>
          <p className="mt-1 max-w-2xl text-sm text-gray-600">
            Any tenant staff member can build and run agents. Supplier-order drafts and inventory changes wait for an authorized human review.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={() => { void Promise.all([agents.refresh(), tasks.refresh()]); }}
            className="inline-flex min-h-[var(--control-min-size)] items-center gap-2 rounded-lg border border-gray-300 bg-white px-3 text-sm font-medium text-gray-700 transition-colors hover:bg-gray-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-600 focus-visible:ring-offset-2"
          >
            <RefreshCw size={16} aria-hidden="true" />
            Refresh
          </button>
          <button
            type="button"
            onClick={openCreateDialog}
            className="inline-flex min-h-[var(--control-min-size)] items-center gap-2 rounded-lg bg-brand-600 px-4 text-sm font-semibold text-white transition-colors hover:bg-brand-700 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-600 focus-visible:ring-offset-2"
          >
            <Bot size={17} aria-hidden="true" />
            Create agent
          </button>
        </div>
      </header>

      <div className="flex flex-wrap items-center gap-x-8 gap-y-2 border-y border-gray-200 py-3 text-sm text-gray-700" aria-label="Automation status">
        <span><strong className="tabular-nums text-gray-950">{agentItems.filter(agent => agent.isEnabled).length}</strong> enabled agents</span>
        <span><strong className="tabular-nums text-gray-950">{approvals.length}</strong> awaiting approval</span>
        <span><strong className="tabular-nums text-gray-950">{assignedTasks.length}</strong> tasks assigned to you</span>
      </div>

      {notice && <p role="status" aria-live="polite" className="text-sm font-medium text-emerald-800">{notice}</p>}

      <div className="grid items-start gap-6 lg:grid-cols-2">
        <section className="min-w-0 overflow-hidden rounded-xl border border-gray-200 bg-white" aria-labelledby="agents-heading">
          <div className="flex items-start justify-between gap-4 border-b border-gray-200 px-5 py-4">
            <div>
              <h2 id="agents-heading" className="text-lg font-semibold text-gray-900">Agent roster</h2>
              <p className="mt-1 text-sm text-gray-600">Triggers, actions, and the most recent result.</p>
            </div>
            <span className="shrink-0 text-sm tabular-nums text-gray-600">{agentItems.length} total</span>
          </div>

          {agents.error ? (
            <div className="p-5"><ErrorBanner error={agents.error} onRetry={() => void agents.refresh()} /></div>
          ) : agents.loading && !agents.data ? (
            <LoadingSpinner message="Loading agents..." />
          ) : agentItems.length === 0 ? (
            <div className="px-5">
              <EmptyState
                icon={<Bot size={34} className="text-gray-400" aria-hidden="true" />}
                title="No automation agents yet"
                description="Create one to monitor an event, run on a schedule, or assign a manual task."
              />
            </div>
          ) : (
            <div>
              {agentItems.map(agent => {
                const venueName = agent.venueId
                  ? venues.data?.find(venue => venue.id === agent.venueId)?.name ?? 'Selected venue'
                  : 'All venues';
                const isBusy = busyId === agent.id;
                const isHistoryOpen = historyAgentId === agent.id;
                return (
                  <article key={agent.id} className="border-b border-gray-100 last:border-b-0">
                    <div className="flex flex-col gap-3 px-5 py-4 sm:flex-row sm:items-start sm:justify-between">
                      <div className="min-w-0">
                        <div className="flex flex-wrap items-center gap-2">
                          <h3 className="font-semibold text-gray-900">{agent.name}</h3>
                          <span className={`rounded-full px-2.5 py-1 text-xs font-medium ${agent.isEnabled ? 'bg-emerald-50 text-emerald-800' : 'bg-gray-100 text-gray-700'}`}>
                            {agent.isEnabled ? 'Enabled' : 'Paused'}
                          </span>
                        </div>
                        <p className="mt-1 text-sm text-gray-700">{triggerLabel(agent)} · {actionLabel(agent.actionType)}</p>
                        <p className="mt-1 text-xs text-gray-600">
                          {venueName} · {agent.recipientUserIds.length
                            ? `${agent.recipientUserIds.length} recipient${agent.recipientUserIds.length === 1 ? '' : 's'}`
                            : 'Creator receives tasks'}
                        </p>
                        <p className="mt-2 text-sm text-gray-700">
                          {agent.lastRun
                            ? <>Last run: <span className="font-medium">{agent.lastRun.status}</span> · {formatDate(agent.lastRun.startedAt)}</>
                            : 'No runs yet'}
                        </p>
                        {agent.lastRun && (agent.lastRun.summary || agent.lastRun.error) && (
                          <p className="mt-1 line-clamp-2 max-w-prose text-sm text-gray-600">
                            {agent.lastRun.summary ?? agent.lastRun.error}
                          </p>
                        )}
                        {agent.lastRun && (
                          <p className="mt-1 max-w-prose text-xs text-gray-600">
                            Why it ran: {agent.lastRun.decisionReason}
                          </p>
                        )}
                      </div>
                      <div className="flex shrink-0 flex-wrap gap-2 sm:justify-end">
                        <button
                          type="button"
                          onClick={() => void runAgent(agent)}
                          disabled={isBusy || !agent.isEnabled}
                          className="inline-flex min-h-[var(--control-min-size)] items-center gap-1.5 rounded-lg border border-gray-300 bg-white px-2.5 text-sm font-medium text-gray-700 transition-colors hover:bg-gray-50 disabled:cursor-not-allowed disabled:opacity-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-600 focus-visible:ring-offset-2"
                        >
                          <Play size={14} aria-hidden="true" /> Run now
                        </button>
                        <button
                          type="button"
                          onClick={() => openEditDialog(agent)}
                          disabled={isBusy}
                          className="inline-flex min-h-[var(--control-min-size)] items-center gap-1.5 rounded-lg border border-gray-300 bg-white px-2.5 text-sm font-medium text-gray-700 transition-colors hover:bg-gray-50 disabled:opacity-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-600 focus-visible:ring-offset-2"
                        >
                          <Pencil size={14} aria-hidden="true" /> Edit
                        </button>
                        <button
                          type="button"
                          onClick={() => void toggleAgent(agent)}
                          disabled={isBusy}
                          className="inline-flex min-h-[var(--control-min-size)] items-center gap-1.5 rounded-lg border border-gray-300 bg-white px-2.5 text-sm font-medium text-gray-700 transition-colors hover:bg-gray-50 disabled:opacity-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-600 focus-visible:ring-offset-2"
                        >
                          <Power size={14} aria-hidden="true" /> {agent.isEnabled ? 'Pause' : 'Enable'}
                        </button>
                        <button
                          type="button"
                          onClick={() => setHistoryAgentId(isHistoryOpen ? null : agent.id)}
                          disabled={isBusy}
                          className="inline-flex min-h-[var(--control-min-size)] items-center gap-1.5 rounded-lg border border-gray-300 bg-white px-2.5 text-sm font-medium text-gray-700 transition-colors hover:bg-gray-50 disabled:opacity-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-600 focus-visible:ring-offset-2"
                        >
                          <Clock3 size={14} aria-hidden="true" /> {isHistoryOpen ? 'Hide history' : 'History'}
                        </button>
                        <button
                          type="button"
                          onClick={() => void deleteAgent(agent)}
                          disabled={isBusy}
                          aria-label={`Delete ${agent.name}`}
                          className="inline-flex min-h-[var(--control-min-size)] items-center gap-1.5 rounded-lg border border-gray-300 bg-white px-2.5 text-sm font-medium text-gray-700 transition-colors hover:border-red-300 hover:bg-red-50 hover:text-red-800 disabled:opacity-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-600 focus-visible:ring-offset-2"
                        >
                          <Trash2 size={14} aria-hidden="true" /> Delete
                        </button>
                      </div>
                    </div>
                    {isHistoryOpen && (
                      <div className="border-t border-gray-100 bg-gray-50/70 px-5 py-4">
                        <h4 className="text-sm font-semibold text-gray-900">Recent runs</h4>
                        {runs.error ? (
                          <div className="mt-3"><ErrorBanner error={runs.error} onRetry={() => void runs.refresh()} /></div>
                        ) : runs.loading && !runs.data ? (
                          <p className="mt-2 text-sm text-gray-600">Loading run history...</p>
                        ) : !runs.data?.length ? (
                          <p className="mt-2 text-sm text-gray-600">No runs have been recorded.</p>
                        ) : (
                          <ul className="mt-2 divide-y divide-gray-200">
                            {runs.data.map(run => (
                              <li key={run.id} className="py-2">
                                <div className="flex flex-wrap items-center justify-between gap-2 text-sm">
                                  <span className="font-medium text-gray-900">{run.status} · {run.triggerSource}</span>
                                  <time className="text-gray-600" dateTime={run.startedAt}>{formatDate(run.startedAt)}</time>
                                </div>
                                {(run.summary || run.error) && (
                                  <p className="mt-1 text-sm text-gray-700">{run.summary ?? run.error}</p>
                                )}
                                <p className="mt-1 text-sm text-gray-600">Why it ran: {run.decisionReason}</p>
                              </li>
                            ))}
                          </ul>
                        )}
                      </div>
                    )}
                  </article>
                );
              })}
            </div>
          )}
        </section>

        <section className="min-w-0 overflow-hidden rounded-xl border border-gray-200 bg-white" aria-labelledby="work-heading">
          <div className="border-b border-gray-200 px-5 py-4">
            <h2 id="work-heading" className="text-lg font-semibold text-gray-900">Active work</h2>
            <p className="mt-1 text-sm text-gray-600">Review protected actions and finish tasks assigned to you.</p>
          </div>

          {tasks.error ? (
            <div className="p-5"><ErrorBanner error={tasks.error} onRetry={() => void tasks.refresh()} /></div>
          ) : tasks.loading && !tasks.data ? (
            <LoadingSpinner message="Loading active work..." />
          ) : (
            <div>
              <section className="border-b border-gray-200" aria-labelledby="approvals-heading">
                <div className="flex items-center justify-between gap-3 px-5 py-3">
                  <h3 id="approvals-heading" className="flex items-center gap-2 font-semibold text-gray-900">
                    <ShieldAlert size={17} className="text-amber-700" aria-hidden="true" />
                    Needs your approval
                  </h3>
                  <span className="text-sm tabular-nums text-gray-600">{approvals.length}</span>
                </div>
                {approvals.length === 0 ? (
                  <p className="px-5 pb-4 text-sm text-gray-600">No approval requests are waiting.</p>
                ) : (
                  <ul className="divide-y divide-gray-100">
                    {approvals.map(task => (
                      <li key={task.id} className="bg-amber-50/45 px-5 py-4">
                        <div className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
                          <div className="min-w-0">
                            <span className="text-xs font-semibold uppercase tracking-wide text-amber-900">{taskKind(task)}</span>
                            <h4 className="mt-1 font-semibold text-gray-950">{task.title}</h4>
                            <p className="mt-1 whitespace-pre-line text-sm text-gray-700">{task.description}</p>
                            <p className="mt-2 text-sm text-gray-700"><span className="font-medium">Why this was created:</span> {task.decisionReason}</p>
                            <p className="mt-2 text-xs text-gray-600">{task.agentName} · {formatDate(task.createdAt)}</p>
                            <TaskFeedback task={task} onSubmit={submitTaskFeedback} />
                          </div>
                          <div className="flex shrink-0 gap-2">
                            <button
                              type="button"
                              onClick={() => void handleTaskAction(task, 'approve')}
                              disabled={busyId === task.id}
                              className="inline-flex min-h-[var(--control-min-size)] items-center gap-1.5 rounded-lg bg-emerald-700 px-3 text-sm font-semibold text-white transition-colors hover:bg-emerald-800 disabled:opacity-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-700 focus-visible:ring-offset-2"
                            >
                              <Check size={15} aria-hidden="true" /> Approve
                            </button>
                            <button
                              type="button"
                              onClick={() => void handleTaskAction(task, 'reject')}
                              disabled={busyId === task.id}
                              className="inline-flex min-h-[var(--control-min-size)] items-center gap-1.5 rounded-lg border border-gray-300 bg-white px-3 text-sm font-medium text-gray-700 transition-colors hover:bg-gray-50 disabled:opacity-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-600 focus-visible:ring-offset-2"
                            >
                              <X size={15} aria-hidden="true" /> Reject
                            </button>
                          </div>
                        </div>
                      </li>
                    ))}
                  </ul>
                )}
              </section>

              <section aria-labelledby="assigned-heading">
                <div className="flex items-center justify-between gap-3 px-5 py-3">
                  <h3 id="assigned-heading" className="font-semibold text-gray-900">Assigned to you</h3>
                  <span className="text-sm tabular-nums text-gray-600">{assignedTasks.length}</span>
                </div>
                {assignedTasks.length === 0 ? (
                  <p className="px-5 pb-4 text-sm text-gray-600">No open tasks are assigned to you.</p>
                ) : (
                  <ul className="divide-y divide-gray-100">
                    {assignedTasks.map(task => (
                      <li key={task.id} className="px-5 py-4">
                        <div className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
                          <div className="min-w-0">
                            <span className="text-xs font-semibold uppercase tracking-wide text-gray-600">{taskKind(task)}</span>
                            <h4 className="mt-1 font-semibold text-gray-900">{task.title}</h4>
                            <p className="mt-1 whitespace-pre-line text-sm text-gray-700">{task.description}</p>
                            <p className="mt-2 text-sm text-gray-700"><span className="font-medium">Why this was created:</span> {task.decisionReason}</p>
                            <p className="mt-2 text-xs text-gray-600">{task.agentName} · {formatDate(task.createdAt)}</p>
                            <TaskFeedback task={task} onSubmit={submitTaskFeedback} />
                          </div>
                          <button
                            type="button"
                            onClick={() => void handleTaskAction(task, 'complete')}
                            disabled={busyId === task.id}
                            className="inline-flex min-h-[var(--control-min-size)] shrink-0 items-center justify-center gap-1.5 rounded-lg border border-gray-300 bg-white px-3 text-sm font-medium text-gray-700 transition-colors hover:bg-gray-50 disabled:opacity-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-600 focus-visible:ring-offset-2"
                          >
                            <Check size={15} aria-hidden="true" /> Mark complete
                          </button>
                        </div>
                      </li>
                    ))}
                  </ul>
                )}
              </section>

              <section className="border-t border-gray-200 bg-indigo-50/40 px-5 py-4" aria-labelledby="suggestions-heading">
                <h3 id="suggestions-heading" className="flex items-center gap-2 font-semibold text-gray-900">
                  <Lightbulb size={17} className="text-indigo-700" aria-hidden="true" />
                  Improvement suggestions
                </h3>
                {suggestions.error ? (
                  <div className="mt-3"><ErrorBanner error={suggestions.error} onRetry={() => void suggestions.refresh()} /></div>
                ) : suggestions.loading && !suggestions.data ? (
                  <p className="mt-2 text-sm text-gray-600">Checking recent feedback...</p>
                ) : !suggestions.data?.length ? (
                  <p className="mt-2 text-sm text-gray-600">
                    Suggestions appear after at least 3 reports of the same issue on different tasks within 90 days. The system will never edit an agent automatically.
                  </p>
                ) : (
                  <ul className="mt-3 space-y-3">
                    {suggestions.data.map(suggestion => (
                      <li key={`${suggestion.automationAgentId}-${suggestion.feedbackCategory}`} className="text-sm">
                        <p className="font-medium text-gray-900">
                          {suggestion.agentName} · {suggestion.feedbackCount} reports of {feedbackLabel(suggestion.feedbackCategory)}
                        </p>
                        <p className="mt-1 text-gray-700">{suggestion.suggestion}</p>
                        <p className="mt-1 text-xs text-gray-600">Review this suggestion and edit the agent manually if appropriate.</p>
                      </li>
                    ))}
                  </ul>
                )}
              </section>
            </div>
          )}
        </section>
      </div>

      {dialogOpen && (
        <Modal
          title={editingAgent ? 'Edit automation' : 'Create an automation'}
          onClose={() => { if (!saving) setDialogOpen(false); }}
          wide
        >
          <form onSubmit={event => void saveAgent(event)} className="space-y-5">
            {formError && <ErrorBanner error={formError} />}
            <div className="grid gap-4 sm:grid-cols-2">
              <label className="block text-sm font-medium text-gray-800">
                Agent name
                <input
                  autoFocus
                  required
                  maxLength={100}
                  value={form.name}
                  onChange={event => setForm(current => ({ ...current, name: event.target.value }))}
                  className="input-field mt-1.5 w-full"
                  placeholder="e.g. Order follow-up"
                />
              </label>
              <label className="block text-sm font-medium text-gray-800">
                Trigger
                <select
                  value={form.triggerType}
                  onChange={event => changeTriggerType(event.target.value as AgentFormValues['triggerType'])}
                  className="input-field mt-1.5 w-full"
                >
                  <option value="Event">When an event occurs</option>
                  <option value="Scheduled">On a schedule</option>
                  <option value="Manual">Run manually</option>
                </select>
              </label>
              <label className="block text-sm font-medium text-gray-800">
                Action
                <select
                  value={form.actionType}
                  onChange={event => changeActionType(event.target.value)}
                  className="input-field mt-1.5 w-full"
                >
                  {availableActions.map(option => <option key={option.value} value={option.value}>{option.label}</option>)}
                </select>
                {!availableActions.length && (
                  <span className="mt-1 block text-xs text-red-700">Your role does not currently have permission for an automation action.</span>
                )}
              </label>
              {form.triggerType === 'Event' ? (
                <label className="block text-sm font-medium text-gray-800">
                  Event
                  <select
                    value={form.eventType}
                    onChange={event => setForm(current => ({ ...current, eventType: event.target.value }))}
                    disabled={form.actionType !== 'AssignTask'}
                    className="input-field mt-1.5 w-full disabled:bg-gray-100"
                  >
                    {form.actionType !== 'DraftSupplierOrders' && <option value="Order.Placed">Order placed</option>}
                    {form.actionType !== 'MonitorOrders' && <option value="Inventory.LowStock">Low stock detected</option>}
                  </select>
                </label>
              ) : form.triggerType === 'Scheduled' ? (
                <label className="block text-sm font-medium text-gray-800">
                  Run every (minutes)
                  <input
                    type="number"
                    min={15}
                    max={10080}
                    step={1}
                    required
                    value={form.scheduleIntervalMinutes}
                    onChange={event => setForm(current => ({ ...current, scheduleIntervalMinutes: event.target.value }))}
                    className="input-field mt-1.5 w-full"
                  />
                </label>
              ) : (
                <p className="self-center text-sm text-gray-600">This agent only runs when someone selects Run now.</p>
              )}
              <label className="block text-sm font-medium text-gray-800">
                Venue
                <select
                  value={form.venueId}
                  onChange={event => setForm(current => ({ ...current, venueId: event.target.value, inventoryItemId: '' }))}
                  className="input-field mt-1.5 w-full"
                >
                  <option value="">{form.actionType === 'DraftSupplierOrders' || form.actionType === 'AdjustInventory' ? 'Select a venue' : 'All venues'}</option>
                  {(venues.data ?? []).map(venue => <option key={venue.id} value={venue.id}>{venue.name}</option>)}
                </select>
                {venues.error && <span className="mt-1 block text-xs text-red-700">Could not load venues. {venues.error}</span>}
              </label>
              {form.actionType === 'AdjustInventory' && (
                <>
                  <label className="block text-sm font-medium text-gray-800">
                    Inventory item
                    <select
                      required
                      value={form.inventoryItemId}
                      onChange={event => setForm(current => ({ ...current, inventoryItemId: event.target.value }))}
                      disabled={!form.venueId || inventory.loading}
                      className="input-field mt-1.5 w-full disabled:bg-gray-100"
                    >
                      <option value="">{inventory.loading ? 'Loading inventory...' : 'Select an item'}</option>
                      {(inventory.data?.items ?? []).map(item => (
                        <option key={item.id} value={item.id}>{item.name} ({item.currentQuantity} {item.unit})</option>
                      ))}
                    </select>
                    {inventory.error && <span className="mt-1 block text-xs text-red-700">{inventory.error}</span>}
                  </label>
                  <label className="block text-sm font-medium text-gray-800">
                    Quantity change
                    <input
                      type="number"
                      step="any"
                      required
                      value={form.quantityDelta}
                      onChange={event => setForm(current => ({ ...current, quantityDelta: event.target.value }))}
                      className="input-field mt-1.5 w-full"
                      placeholder="Positive to add; negative to subtract"
                    />
                  </label>
                </>
              )}
            </div>

            {form.actionType === 'AssignTask' && (
              <div className="grid gap-4 sm:grid-cols-2">
                <label className="block text-sm font-medium text-gray-800">
                  Task title
                  <input
                    required
                    maxLength={160}
                    value={form.taskTitle}
                    onChange={event => setForm(current => ({ ...current, taskTitle: event.target.value }))}
                    className="input-field mt-1.5 w-full"
                  />
                </label>
                <label className="block text-sm font-medium text-gray-800">
                  Task description
                  <textarea
                    required
                    maxLength={1000}
                    rows={3}
                    value={form.taskDescription}
                    onChange={event => setForm(current => ({ ...current, taskDescription: event.target.value }))}
                    className="input-field mt-1.5 w-full"
                  />
                </label>
              </div>
            )}

            <label className="block text-sm font-medium text-gray-800">
              Notes
              <textarea
                maxLength={500}
                rows={2}
                value={form.notes}
                onChange={event => setForm(current => ({ ...current, notes: event.target.value }))}
                className="input-field mt-1.5 w-full"
                placeholder="Optional context for this agent"
              />
            </label>

            <div>
              <label htmlFor="automation-recipients" className="block text-sm font-medium text-gray-800">
                Task recipients
              </label>
              <p className="mt-1 text-xs text-gray-600">Select one or more active users. If left blank, the agent creator receives the work.</p>
              {recipients.error ? (
                <div className="mt-2"><ErrorBanner error={recipients.error} onRetry={() => void recipients.refresh()} /></div>
              ) : (
                <select
                  id="automation-recipients"
                  multiple
                  size={Math.min(5, Math.max(2, recipients.data?.length ?? 2))}
                  value={form.recipientUserIds}
                  onChange={event => setForm(current => ({
                    ...current,
                    recipientUserIds: Array.from(event.target.selectedOptions, option => option.value),
                  }))}
                  className="input-field mt-1.5 w-full"
                >
                  {(recipients.data ?? []).map(recipient => (
                    <option key={recipient.id} value={recipient.id}>{recipient.name}</option>
                  ))}
                </select>
              )}
            </div>

            {(form.actionType === 'DraftSupplierOrders' || form.actionType === 'AdjustInventory') && (
              <p className="rounded-lg border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-950">
                Any tenant staff member can configure and run this agent. It creates a review request only; inventory changes and supplier-order drafts take effect only after a person with the relevant permission approves them. Supplier orders are never sent automatically.
              </p>
            )}

            <div className="flex flex-wrap justify-end gap-2 border-t border-gray-200 pt-4">
              <button
                type="button"
                onClick={() => setDialogOpen(false)}
                disabled={saving}
                className="inline-flex min-h-[var(--control-min-size)] items-center justify-center rounded-lg border border-gray-300 bg-white px-4 text-sm font-medium text-gray-700 hover:bg-gray-50 disabled:opacity-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-600 focus-visible:ring-offset-2"
              >
                Cancel
              </button>
              <button
                type="submit"
                disabled={saving}
                className="inline-flex min-h-[var(--control-min-size)] items-center justify-center rounded-lg bg-brand-600 px-4 text-sm font-semibold text-white hover:bg-brand-700 disabled:cursor-not-allowed disabled:opacity-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-600 focus-visible:ring-offset-2"
              >
                {saving ? 'Saving...' : editingAgent ? 'Save changes' : 'Create agent'}
              </button>
            </div>
          </form>
        </Modal>
      )}
    </div>
  );
}
