import { confirmAction } from '../../components/shared';
import { useState, useEffect, useRef } from 'react';
import { Receipt, Settings, CreditCard, FileText, RefreshCw, XCircle, AlertCircle, Boxes, ArrowLeftRight } from 'lucide-react';
import { usePlatformAdminAuth } from '../../hooks/usePlatformAdminAuth';
import { api } from '../../lib/api';
import type { SubscriptionPlan, TenantSubscription, SubscriptionInvoice, PlatformBillingConfig, PlatformSettlementConfig, PlatformModuleCatalogItem, PlatformBundleCatalogItem, TenantModuleSubscriptionItem, TenantEntitlementsResult, TenantUsageSummaryItem, TenantAddonRequestItem } from '../../lib/platformAdminTypes';

const API_BASE = '/api/v1';

type BillingTabKey = 'subscriptions' | 'plans' | 'modules' | 'invoices' | 'transactions' | 'config';
type BillingResourceKey = 'plans' | 'subscriptions' | 'invoices' | 'billingConfig' | 'settlementConfig' | 'modules' | 'bundles';

const SHARED_BILLING_RESOURCES: BillingResourceKey[] = ['plans', 'subscriptions', 'modules', 'bundles'];
const BILLING_TAB_RESOURCES: Record<BillingTabKey, BillingResourceKey[]> = {
  subscriptions: ['subscriptions'],
  plans: ['plans', 'modules', 'bundles'],
  modules: ['plans', 'subscriptions', 'modules', 'bundles'],
  invoices: ['invoices'],
  transactions: ['invoices', 'billingConfig'],
  config: ['billingConfig', 'settlementConfig'],
};
const BILLING_RESOURCE_PATHS: Record<BillingResourceKey, string> = {
  plans: '/platform-admin/subscriptions/plans',
  subscriptions: '/platform-admin/subscriptions',
  invoices: '/platform-admin/subscriptions/invoices',
  billingConfig: '/platform-admin/subscriptions/billing-config',
  settlementConfig: '/platform-admin/subscriptions/billing-config/beneficiary',
  modules: '/platform-admin/subscriptions/modules',
  bundles: '/platform-admin/subscriptions/bundles',
};
const BILLING_RESOURCE_LABELS: Record<BillingResourceKey, string> = {
  plans: 'Plans',
  subscriptions: 'Subscriptions',
  invoices: 'Invoices',
  billingConfig: 'Billing config',
  settlementConfig: 'Platform beneficiary',
  modules: 'Modules',
  bundles: 'Base bundles',
};

async function fetchBillingResource(resource: BillingResourceKey): Promise<unknown> {
  const response = await api.fetchRaw(`${API_BASE}${BILLING_RESOURCE_PATHS[resource]}`, {
    headers: { 'Content-Type': 'application/json' },
  });
  if (resource === 'billingConfig' && response.status === 404) return null;
  if (!response.ok) {
    const data = await response.json().catch(() => null) as { error?: unknown; message?: unknown } | null;
    const details = typeof data?.error === 'string'
      ? data.error
      : typeof data?.message === 'string' ? data.message : `Request failed (${response.status})`;
    throw new Error(`${BILLING_RESOURCE_LABELS[resource]}: ${details}`);
  }
  return response.json();
}

export function PlatformAdminBillingPage() {
  const { admin } = usePlatformAdminAuth();
  const headers = { 'Content-Type': 'application/json' };
  const [activeTab, setActiveTab] = useState<BillingTabKey>('subscriptions');
  const [visitedTabs, setVisitedTabs] = useState<Set<BillingTabKey>>(() => new Set(['subscriptions']));
  const [plans, setPlans] = useState<SubscriptionPlan[]>([]);
  const [subscriptions, setSubscriptions] = useState<TenantSubscription[]>([]);
  const [invoices, setInvoices] = useState<SubscriptionInvoice[]>([]);
  const [billingConfig, setBillingConfig] = useState<PlatformBillingConfig | null>(null);
  const [settlementConfig, setSettlementConfig] = useState<PlatformSettlementConfig | null>(null);
  const [modules, setModules] = useState<PlatformModuleCatalogItem[]>([]);
  const [bundles, setBundles] = useState<PlatformBundleCatalogItem[]>([]);
  const [loadingResources, setLoadingResources] = useState<Set<BillingResourceKey>>(() => new Set(SHARED_BILLING_RESOURCES));
  const [resourceErrors, setResourceErrors] = useState<Partial<Record<BillingResourceKey, string>>>({});
  const [actionMessage, setActionMessage] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);
  const loadedResources = useRef(new Set<BillingResourceKey>());
  const inFlightResources = useRef(new Map<BillingResourceKey, { version: number; promise: Promise<unknown> }>());
  const resourceVersions = useRef(new Map<BillingResourceKey, number>());
  const lifecycleVersion = useRef(0);

  useEffect(() => {
    const generation = ++lifecycleVersion.current;
    void loadResources(SHARED_BILLING_RESOURCES, generation);
    return () => { lifecycleVersion.current += 1; };
  }, []);

  function applyResource(resource: BillingResourceKey, data: unknown) {
    switch (resource) {
      case 'plans': setPlans(data as SubscriptionPlan[]); break;
      case 'subscriptions': setSubscriptions(data as TenantSubscription[]); break;
      case 'invoices': setInvoices(data as SubscriptionInvoice[]); break;
      case 'billingConfig': setBillingConfig(data as PlatformBillingConfig | null); break;
      case 'settlementConfig': setSettlementConfig(data as PlatformSettlementConfig); break;
      case 'modules': setModules(data as PlatformModuleCatalogItem[]); break;
      case 'bundles': setBundles(data as PlatformBundleCatalogItem[]); break;
    }
  }

  function getResourceRequest(resource: BillingResourceKey, force: boolean) {
    const current = inFlightResources.current.get(resource);
    if (current && !force) return current;

    const version = (resourceVersions.current.get(resource) ?? 0) + 1;
    resourceVersions.current.set(resource, version);
    const request = { version, promise: fetchBillingResource(resource) };
    inFlightResources.current.set(resource, request);
    return request;
  }

  async function loadResources(resources: readonly BillingResourceKey[], generation = lifecycleVersion.current, force = false) {
    if (generation !== lifecycleVersion.current) return;
    const needed = [...new Set(resources)].filter(resource => force || !loadedResources.current.has(resource));
    if (!needed.length) return;

    const requests = needed.map(resource => ({ resource, ...getResourceRequest(resource, force) }));
    setLoadingResources(current => new Set([...current, ...needed]));
    setResourceErrors(current => {
      const next = { ...current };
      requests.forEach(({ resource, version }) => {
        if (resourceVersions.current.get(resource) === version) delete next[resource];
      });
      return next;
    });

    const results = await Promise.allSettled(requests.map(request => request.promise));
    requests.forEach(request => {
      const current = inFlightResources.current.get(request.resource);
      if (current?.version === request.version && current.promise === request.promise) {
        inFlightResources.current.delete(request.resource);
      }
    });
    if (generation !== lifecycleVersion.current) return;

    const completed: BillingResourceKey[] = [];
    const errors: Partial<Record<BillingResourceKey, string>> = {};
    results.forEach((result, index) => {
      const request = requests[index];
      if (!request || resourceVersions.current.get(request.resource) !== request.version) return;
      completed.push(request.resource);
      if (result.status === 'fulfilled') {
        applyResource(request.resource, result.value);
        loadedResources.current.add(request.resource);
      } else {
        errors[request.resource] = result.reason instanceof Error
          ? result.reason.message
          : String(result.reason);
      }
    });

    setLoadingResources(current => {
      const next = new Set(current);
      completed.forEach(resource => next.delete(resource));
      return next;
    });
    setResourceErrors(current => {
      const next = { ...current };
      completed.forEach(resource => {
        const error = errors[resource];
        if (error) next[resource] = error;
        else delete next[resource];
      });
      return next;
    });
  }

  function activateTab(tab: BillingTabKey) {
    setActiveTab(tab);
    setVisitedTabs(current => new Set(current).add(tab));
    void loadResources(BILLING_TAB_RESOURCES[tab]);
  }

  async function cancelSubscription(subscriptionId: string) {
    if (!await confirmAction('Cancel this subscription? The tenant will lose access at the end of their billing period.')) return;
    setActionMessage(null);
    setActionError(null);
    try {
      const res = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/${subscriptionId}/cancel`, {
        method: 'POST', headers
      });
      if (res.ok) {
        setActionMessage('Subscription cancelled.');
        await loadResources(['subscriptions'], lifecycleVersion.current, true);
      } else {
        const data = await res.json().catch(() => ({}));
        setActionError(data.error || data.message || 'Failed to cancel subscription.');
      }
    } catch (e: any) {
      setActionError(e?.message || 'Failed to cancel subscription.');
    }
  }

  async function renewSubscription(subscriptionId: string) {
    setActionMessage(null);
    setActionError(null);
    try {
      const res = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/${subscriptionId}/renew`, {
        method: 'POST', headers
      });
      const data = await res.json().catch(() => ({}));
      if (res.ok) {
        setActionMessage(data.message || 'Payment processed.');
        await loadResources(['subscriptions'], lifecycleVersion.current, true);
      } else {
        setActionError(data.error || data.message || 'Failed to renew subscription.');
      }
    } catch (e: any) {
      setActionError(e?.message || 'Failed to renew subscription.');
    }
  }

  async function reconcileInvoice(invoice: SubscriptionInvoice, externalReference: string) {
    if (!await confirmAction(`Confirm that ${invoice.currency} ${invoice.amount.toFixed(2)} has been received for this invoice? This manually marks it paid and activates or extends the subscription.`)) return;
    setActionMessage(null);
    setActionError(null);
    try {
      const res = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/invoices/${invoice.id}/reconcile`, {
        method: 'POST',
        headers,
        body: JSON.stringify({ externalReference: externalReference.trim() || null }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        setActionError(data.error || data.message || 'Failed to reconcile subscription payment.');
        return;
      }
      setActionMessage(data.message || 'Payment reconciled.');
      await loadResources(['invoices', 'subscriptions'], lifecycleVersion.current, true);
    } catch (e: any) {
      setActionError(e?.message || 'Failed to reconcile subscription payment.');
    }
  }

  const tabs: { key: BillingTabKey; label: string; icon: React.ReactNode }[] = [
    { key: 'subscriptions', label: 'Subscriptions', icon: <CreditCard size={16} /> },
    { key: 'plans', label: 'Plans', icon: <Receipt size={16} /> },
    { key: 'modules', label: 'Modules & Entitlements', icon: <Boxes size={16} /> },
    { key: 'invoices', label: 'Invoices', icon: <FileText size={16} /> },
    { key: 'transactions', label: 'Transactions', icon: <ArrowLeftRight size={16} /> },
    { key: 'config', label: 'Billing Config', icon: <Settings size={16} /> },
  ];

  const updateInvoicesFromTransactions = async () => {
    await loadResources(['invoices'], lifecycleVersion.current, true);
  };

  return (
    <div className="space-y-6">
      {/* Header */}
      <div className="flex items-center justify-between">
        <div>
          <h2 className="text-2xl font-bold text-slate-800">Subscription Billing</h2>
          <p className="text-sm text-slate-500 mt-1">Manage tenant subscriptions and the platform payment gateway</p>
        </div>
        <div className="flex items-center gap-3">
          <div className="px-3 py-1.5 bg-emerald-50 rounded-lg border border-emerald-200">
            <span className="text-xs font-semibold text-emerald-700">
              {subscriptions.filter(s => s.status === 'active').length} Active
            </span>
          </div>
          <div className="px-3 py-1.5 bg-amber-50 rounded-lg border border-amber-200">
            <span className="text-xs font-semibold text-amber-700">
              {subscriptions.filter(s => s.status === 'past_due' && new Date(s.currentPeriodEnd).getTime() <= Date.now()).length} Past Due
            </span>
          </div>
          <div className="px-3 py-1.5 bg-red-50 rounded-lg border border-red-200">
            <span className="text-xs font-semibold text-red-700">
              {subscriptions.filter(s => s.status === 'payment_failed' || (s.status === 'past_due' && new Date(s.currentPeriodEnd).getTime() > Date.now())).length} Payment Failed
            </span>
          </div>
        </div>
      </div>

      {actionError && (
        <div role="alert" className="p-4 bg-red-50 border border-red-200 rounded-xl">
          <p className="text-sm font-medium text-red-800">Action failed</p>
          <p className="mt-1 text-sm text-red-700 whitespace-pre-wrap wrap-break-word">{actionError}</p>
        </div>
      )}
      {actionMessage && (
        <div role="status" className="p-4 bg-emerald-50 border border-emerald-200 rounded-xl text-sm text-emerald-700">{actionMessage}</div>
      )}

      {/* Tabs */}
      <div className="workspace-tabs" role="tablist" aria-label="Subscription billing sections">
        {tabs.map((tab, index) => (
          <button
            key={tab.key}
            id={`billing-tab-${tab.key}`}
            type="button"
            role="tab"
            aria-selected={activeTab === tab.key}
            aria-controls={`billing-tabpanel-${tab.key}`}
            tabIndex={activeTab === tab.key ? 0 : -1}
            onClick={() => activateTab(tab.key)}
            onKeyDown={event => {
              const nextIndex = event.key === 'ArrowRight' ? (index + 1) % tabs.length
                : event.key === 'ArrowLeft' ? (index - 1 + tabs.length) % tabs.length
                  : event.key === 'Home' ? 0 : event.key === 'End' ? tabs.length - 1 : -1;
              if (nextIndex < 0) return;
              event.preventDefault();
              const nextTab = tabs[nextIndex];
              if (!nextTab) return;
              activateTab(nextTab.key);
              document.getElementById(`billing-tab-${nextTab.key}`)?.focus();
            }}
            className="workspace-tab"
          >
            {tab.icon}
            {tab.label}
          </button>
        ))}
      </div>

      {tabs.map(tab => {
        const resources = BILLING_TAB_RESOURCES[tab.key];
        const isLoading = resources.some(resource => loadingResources.has(resource));
        const errors = resources.map(resource => resourceErrors[resource]).filter((message): message is string => !!message);
        return (
          <div
            key={tab.key}
            id={`billing-tabpanel-${tab.key}`}
            role="tabpanel"
            aria-labelledby={`billing-tab-${tab.key}`}
            tabIndex={activeTab === tab.key ? 0 : -1}
            hidden={activeTab !== tab.key}
            className="min-w-0"
          >
            {visitedTabs.has(tab.key) && isLoading && (
              <div role="status" className="flex items-center justify-center gap-2 py-12 text-sm text-slate-500">
                <RefreshCw className="animate-spin text-indigo-500" size={20} />
                Loading {tab.label.toLowerCase()}…
              </div>
            )}
            {visitedTabs.has(tab.key) && !isLoading && errors.length > 0 && (
              <div role="alert" className="rounded-xl border border-red-200 bg-red-50 p-4">
                <p className="text-sm font-medium text-red-800">Could not load {tab.label.toLowerCase()}</p>
                <ul className="mt-1 whitespace-pre-wrap text-sm text-red-700">
                  {errors.map((message, index) => <li key={`${index}-${message}`}>{message}</li>)}
                </ul>
                <button type="button" className="mt-3 inline-flex items-center gap-2 text-sm font-medium text-red-800 hover:underline" onClick={() => void loadResources(resources)}>
                  <RefreshCw size={14} aria-hidden="true" /> Retry
                </button>
              </div>
            )}
            {visitedTabs.has(tab.key) && !isLoading && errors.length === 0 && (
              <>
                {tab.key === 'subscriptions' && (
                  <SubscriptionsTab
                    subscriptions={subscriptions}
                    onCancel={cancelSubscription}
                    onRenew={renewSubscription}
                  />
                )}
                {tab.key === 'plans' && (
                  <PlansTab plans={plans} modules={modules} bundles={bundles} onChanged={() => {
                    void loadResources(['plans'], lifecycleVersion.current, true);
                  }} />
                )}
                {tab.key === 'modules' && (
                  <ModulesTab
                    modules={modules}
                    bundles={bundles}
                    plans={plans}
                    subscriptions={subscriptions}
                    onChanged={resource => { void loadResources([resource], lifecycleVersion.current, true); }}
                  />
                )}
                {tab.key === 'invoices' && <InvoicesTab invoices={invoices} onReconcile={reconcileInvoice} />}
                {tab.key === 'transactions' && (
                  <PlatformSettlementPanel
                    active={activeTab === 'transactions'}
                    invoices={invoices}
                    billingConfig={billingConfig}
                    onInvoicesUpdated={updateInvoicesFromTransactions}
                  />
                )}
                {tab.key === 'config' && (
                  <BillingConfigTab
                    config={billingConfig}
                    settlementConfig={settlementConfig}
                    readOnly={admin?.role === 'SupportViewer'}
                    onSaved={() => { void loadResources(['billingConfig'], lifecycleVersion.current, true); }}
                    onBeneficiarySaved={setSettlementConfig}
                  />
                )}
              </>
            )}
          </div>
        );
      })}
    </div>
  );
}

function SubscriptionsTab({
  subscriptions,
  onCancel,
  onRenew,
}: {
  subscriptions: TenantSubscription[];
  onCancel: (id: string) => void;
  onRenew: (id: string) => void;
}) {
  const statusColors: Record<string, string> = {
    active: 'bg-emerald-50 text-emerald-700 border-emerald-200',
    pending: 'bg-amber-50 text-amber-700 border-amber-200',
    payment_failed: 'bg-red-50 text-red-700 border-red-200',
    past_due: 'bg-red-50 text-red-700 border-red-200',
    cancelled: 'bg-slate-100 text-slate-600 border-slate-200',
    expired: 'bg-slate-100 text-slate-500 border-slate-200',
  };

  return (
    <div className="bg-white rounded-xl border border-slate-200 overflow-hidden">
      <div className="overflow-x-auto">
        <table className="w-full">
          <thead className="bg-slate-50 border-b border-slate-200">
            <tr>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Tenant</th>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Plan</th>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Amount</th>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Status</th>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Period</th>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Payment</th>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Actions</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {subscriptions.length === 0 ? (
              <tr>
                <td colSpan={7} className="px-4 py-8 text-center text-sm text-slate-400">
                  No subscriptions yet
                </td>
              </tr>
            ) : (
              subscriptions.map(sub => (
                <tr key={sub.id} className="hover:bg-slate-50/50">
                  <td className="px-4 py-3">
                    <div>
                      <div className="text-sm font-medium text-slate-800">{sub.tenantName}</div>
                      <div className="text-xs text-slate-400">{sub.subdomain}</div>
                    </div>
                  </td>
                  <td className="px-4 py-3">
                    <div className="text-sm font-medium text-slate-700">{sub.planName}</div>
                    <div className="text-xs text-slate-400">{sub.billingCycle}</div>
                  </td>
                  <td className="px-4 py-3 text-sm font-semibold text-slate-700">
                    {sub.currency} {sub.amount.toFixed(2)}
                  </td>
                  <td className="px-4 py-3">
                    {(() => {
                      const periodHasEnded = new Date(sub.currentPeriodEnd).getTime() <= Date.now();
                      const paymentFailed = sub.status === 'payment_failed'
                        || (sub.status === 'past_due' && !periodHasEnded);
                      const statusLabel = paymentFailed
                        ? (sub.lastPaymentAt ? 'Renewal failed' : 'Payment failed')
                        : sub.status.replace('_', ' ');
                      return (
                        <span className={`inline-flex px-2 py-0.5 text-xs font-medium rounded-full border ${statusColors[paymentFailed ? 'payment_failed' : sub.status] || 'bg-slate-100 text-slate-600'}`}>
                          {statusLabel}
                        </span>
                      );
                    })()}
                  </td>
                  <td className="px-4 py-3 text-xs text-slate-500">
                    <div>{new Date(sub.currentPeriodStart).toLocaleDateString()}</div>
                    <div>to {new Date(sub.currentPeriodEnd).toLocaleDateString()}</div>
                  </td>
                  <td className="px-4 py-3 text-xs text-slate-500">
                    {sub.tenantPaymentMethod && (
                      <div>{sub.tenantPaymentMethod}</div>
                    )}
                    {sub.tenantPaymentPhone && (
                      <div>{sub.tenantPaymentPhone}</div>
                    )}
                  </td>
                  <td className="px-4 py-3">
                    <div className="flex gap-2">
                      {(sub.status === 'payment_failed' || sub.status === 'past_due') && (
                        <button
                          onClick={() => onRenew(sub.id)}
                          className="p-1.5 text-emerald-600 hover:bg-emerald-50 rounded-lg"
                          title="Retry payment"
                        >
                          <RefreshCw size={14} />
                        </button>
                      )}
                      {sub.status === 'active' && (
                        <button
                          onClick={() => onCancel(sub.id)}
                          className="p-1.5 text-red-600 hover:bg-red-50 rounded-lg"
                          title="Cancel subscription"
                        >
                          <XCircle size={14} />
                        </button>
                      )}
                    </div>
                  </td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
}

function PlansTab({ plans, modules, bundles, onChanged }: {
  plans: SubscriptionPlan[]; modules: PlatformModuleCatalogItem[];
  bundles: PlatformBundleCatalogItem[]; onChanged: () => void;
}) {
  const [editingPlanId, setEditingPlanId] = useState<string | null>(null);
  const [form, setForm] = useState({
    planKey: '',
    displayName: '',
    description: '',
    planType: 'paid' as 'paid' | 'free',
    trialDays: '14',
    monthlyPrice: '',
    annualPrice: '',
    discountType: 'none' as 'none' | 'percentage' | 'fixed',
    discountValue: '',
    currency: '',
    maxVenues: '',
    maxStaff: '',
    sortOrder: '',
    moduleKeys: [] as string[],
    bundleKeys: [] as string[],
    isActive: true,
  });
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const offeredAddons = [...new Set(form.bundleKeys.flatMap(key =>
    bundles.find(bundle => bundle.bundleKey === key)?.modules
      .filter(module => !module.includedByDefault).map(module => module.displayName) ?? []))];

  async function handleSave(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true);
    setMessage(null);
    try {
      const body = {
        planKey: form.planKey.trim(),
        displayName: form.displayName.trim(),
        description: form.description.trim() || null,
        planType: form.planType,
        trialDays: form.trialDays.trim() === '' ? null : Number(form.trialDays),
        monthlyPrice: form.monthlyPrice.trim() === '' ? null : Number(form.monthlyPrice),
        annualPrice: form.annualPrice.trim() === '' ? null : Number(form.annualPrice),
        discountType: form.discountType,
        discountValue: form.discountType === 'none' ? null : Number(form.discountValue),
        currency: form.currency.trim(),
        maxVenues: form.maxVenues.trim() === '' ? null : Number(form.maxVenues),
        maxStaff: form.maxStaff.trim() === '' ? null : Number(form.maxStaff),
        sortOrder: form.sortOrder.trim() === '' ? null : Number(form.sortOrder),
        moduleKeys: form.moduleKeys,
        bundleKeys: form.bundleKeys,
        isActive: form.isActive,
      };
      const res = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/plans${editingPlanId ? `/${editingPlanId}` : ''}`, {
        method: editingPlanId ? 'PUT' : 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
      });
      if (res.ok) {
        setMessage(editingPlanId ? 'Plan updated successfully.' : 'Plan created successfully.');
        setEditingPlanId(null);
        setForm({
          planKey: '',
          displayName: '',
          description: '',
          planType: 'paid',
          trialDays: '14',
          monthlyPrice: '',
          annualPrice: '',
          discountType: 'none',
          discountValue: '',
          currency: '',
          maxVenues: '',
          maxStaff: '',
          sortOrder: '',
          moduleKeys: [],
          bundleKeys: [],
          isActive: true,
        });
        onChanged();
      } else {
        const data = await res.json().catch(() => ({}));
        setMessage(`Error: ${data.error || (editingPlanId ? 'Failed to update plan' : 'Failed to create plan')}`);
      }
    } catch (err: any) {
      setMessage(`Error: ${err?.message || (editingPlanId ? 'Failed to update plan' : 'Failed to create plan')}`);
    }
    setSaving(false);
  }

  function editPlan(plan: SubscriptionPlan) {
    setEditingPlanId(plan.id);
    setMessage(null);
    setForm({
      planKey: plan.planKey,
      displayName: plan.displayName,
      description: plan.description || '',
      planType: plan.planType,
      trialDays: plan.trialDays == null ? '' : String(plan.trialDays),
      monthlyPrice: plan.monthlyPrice == null ? '' : String(plan.monthlyPrice),
      annualPrice: plan.annualPrice == null ? '' : String(plan.annualPrice),
      discountType: plan.discountType,
      discountValue: plan.discountValue == null ? '' : String(plan.discountValue),
      currency: plan.currency,
      maxVenues: plan.maxVenues == null ? '' : String(plan.maxVenues),
      maxStaff: plan.maxStaff == null ? '' : String(plan.maxStaff),
      sortOrder: String(plan.sortOrder),
      moduleKeys: plan.manualModuleKeys ?? [],
      bundleKeys: plan.bundleKeys ?? [],
      isActive: plan.isActive,
    });
    document.getElementById('billing-plan-form')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  }

  async function archivePlan(plan: SubscriptionPlan) {
    if (!await confirmAction(`Archive ${plan.displayName}? Existing subscribers keep access, and the plan will no longer be offered for new subscriptions.`)) return;
    setSaving(true);
    setMessage(null);
    try {
      const response = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/plans/${plan.id}`, {
        method: 'DELETE',
      });
      if (!response.ok) {
        const data = await response.json().catch(() => ({}));
        throw new Error(data.error || `Could not archive plan (${response.status}).`);
      }
      setMessage(`${plan.displayName} archived.`);
      onChanged();
    } catch (error) {
      setMessage(`Error: ${error instanceof Error ? error.message : 'Could not archive plan.'}`);
    } finally {
      setSaving(false);
    }
  }

  function configureFreeTier() {
    const freePlan = plans.find(plan => plan.planKey.toLowerCase() === 'free');
    if (freePlan) {
      editPlan(freePlan);
      setForm(current => ({
        ...current,
        planType: 'free',
        trialDays: '',
        monthlyPrice: '0',
        annualPrice: '0',
        discountType: 'none',
        discountValue: '',
      }));
      return;
    }
    setEditingPlanId(null);
    setMessage('Choose the Free tier’s bundles and limits, then save it as an active plan for tenant onboarding.');
    setForm({
      planKey: 'free',
      displayName: 'Free',
      description: '',
      planType: 'free',
      trialDays: '',
      monthlyPrice: '0',
      annualPrice: '0',
      discountType: 'none',
      discountValue: '',
      currency: '',
      maxVenues: '',
      maxStaff: '',
      sortOrder: '0',
      moduleKeys: [],
      bundleKeys: [],
      isActive: true,
    });
    document.getElementById('billing-plan-form')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-slate-200 bg-white p-4">
        <p className="max-w-2xl text-sm text-slate-600">Set up a Free tier by choosing its included bundles and limits. Active plans appear in the new-tenant onboarding selector.</p>
        <button type="button" onClick={configureFreeTier} className="rounded-lg border border-indigo-200 px-3 py-2 text-sm font-medium text-indigo-700 hover:bg-indigo-50">
          {plans.some(plan => plan.planKey.toLowerCase() === 'free') ? 'Edit Free tier' : 'Set up Free tier'}
        </button>
      </div>
      <div id="billing-plan-form" className="bg-white rounded-xl border border-slate-200 p-6 max-w-3xl">
        <h3 className="text-lg font-semibold text-slate-800">{editingPlanId ? 'Edit subscription plan' : 'Create subscription plan'}</h3>
        <p className="mt-1 text-sm text-slate-500">Price changes apply to new subscriptions immediately and existing subscribers at their next renewal. Entitlement and add-on availability follows the selected bundles.</p>

        {message && (
          <div className={`mt-4 p-3 rounded-lg text-sm ${message.startsWith('Error') ? 'bg-red-50 text-red-700' : 'bg-emerald-50 text-emerald-700'}`}>
            {message}
          </div>
        )}

        <form onSubmit={handleSave} className="mt-4 grid grid-cols-1 gap-4 md:grid-cols-2">
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Plan key
            <input
              type="text"
              required
              value={form.planKey}
              onChange={e => setForm(f => ({ ...f, planKey: e.target.value }))}
              className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500"
              placeholder="e.g. starter"
            /></label>
            <p className="mt-1 text-xs text-slate-400">Unique identifier (stored in lowercase).</p>
          </div>
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Display name
            <input
              type="text"
              required
              value={form.displayName}
              onChange={e => setForm(f => ({ ...f, displayName: e.target.value }))}
              className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500"
              placeholder="e.g. Starter"
            /></label>
          </div>
          <div className="md:col-span-2">
            <label className="block text-sm font-medium text-slate-700 mb-1">Description
            <textarea
              value={form.description}
              onChange={e => setForm(f => ({ ...f, description: e.target.value }))}
              className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500"
              rows={2}
              placeholder="Optional short description"
            /></label>
          </div>
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Plan access type
            <select
              value={form.planType}
              onChange={event => {
                const planType = event.target.value as typeof form.planType;
                setForm(current => ({
                  ...current,
                  planType,
                  monthlyPrice: planType === 'free' ? '0' : current.monthlyPrice,
                  annualPrice: planType === 'free' ? '0' : current.annualPrice,
                  discountType: planType === 'free' ? 'none' : current.discountType,
                  discountValue: planType === 'free' ? '' : current.discountValue,
                  trialDays: planType === 'free' ? '' : current.trialDays || '14',
                }));
              }}
              className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm"
            >
              <option value="paid">Paid package</option>
              <option value="free">Free plan</option>
            </select></label>
            <p className="mt-1 text-xs text-slate-500">Free plans stay active until changed or canceled. Paid access requires confirmed payment unless a trial is started.</p>
          </div>
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Trial duration (days)
            <input
              type="number"
              min="1"
              max="365"
              step="1"
              disabled={form.planType === 'free'}
              value={form.trialDays}
              onChange={event => setForm(current => ({ ...current, trialDays: event.target.value }))}
              className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm disabled:bg-slate-50 disabled:text-slate-400"
              placeholder="No trial"
            /></label>
            <p className="mt-1 text-xs text-slate-500">Optional, one trial per tenant for this package. New paid packages default to 14 days.</p>
          </div>
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Monthly price
            <input
              type="number"
              min="0"
              step="0.01"
              disabled={form.planType === 'free'}
              value={form.monthlyPrice}
              onChange={e => setForm(f => ({ ...f, monthlyPrice: e.target.value }))}
              className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500 disabled:bg-slate-50 disabled:text-slate-400"
              placeholder={form.planType === 'free' ? '0' : 'Set price later'}
            /></label>
          </div>
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Annual price
            <input
              type="number"
              min="0"
              step="0.01"
              disabled={form.planType === 'free'}
              value={form.annualPrice}
              onChange={e => setForm(f => ({ ...f, annualPrice: e.target.value }))}
              className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500 disabled:bg-slate-50 disabled:text-slate-400"
              placeholder={form.planType === 'free' ? '0' : 'Optional'}
            /></label>
          </div>
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Discount type
            <select
              value={form.discountType}
              disabled={form.planType === 'free'}
              onChange={event => setForm(current => ({
                ...current,
                discountType: event.target.value as typeof current.discountType,
                discountValue: event.target.value === 'none' ? '' : current.discountValue,
              }))}
              className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm disabled:bg-slate-50 disabled:text-slate-400"
            >
              <option value="none">No discount</option>
              <option value="percentage">Percentage</option>
              <option value="fixed">Fixed amount</option>
            </select></label>
          </div>
          {form.discountType !== 'none' && (
            <div>
              <label className="block text-sm font-medium text-slate-700 mb-1">
                {form.discountType === 'percentage' ? 'Discount percentage' : 'Discount amount'}
              <input
                type="number"
                min="0"
                max={form.discountType === 'percentage' ? '100' : undefined}
                step="0.01"
                required
                value={form.discountValue}
                onChange={event => setForm(current => ({ ...current, discountValue: event.target.value }))}
                className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm"
              /></label>
              <p className="mt-1 text-xs text-slate-500">Applies to the base plan price for each billing cycle, not separately billed add-ons.</p>
            </div>
          )}
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Currency
            <input
              type="text"
              required
              minLength={3}
              maxLength={3}
              value={form.currency}
              onChange={e => setForm(f => ({ ...f, currency: e.target.value }))}
              className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500"
              placeholder="ISO 4217 code"
            /></label>
          </div>
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Sort order
            <input
              type="number"
              step="1"
              value={form.sortOrder}
              onChange={e => setForm(f => ({ ...f, sortOrder: e.target.value }))}
              className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500"
              placeholder="0"
            /></label>
          </div>
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Max venues
            <input
              type="number"
              min="1"
              step="1"
              value={form.maxVenues}
              onChange={e => setForm(f => ({ ...f, maxVenues: e.target.value }))}
              className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500"
              placeholder="Leave blank for unlimited"
            /></label>
          </div>
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Max staff
            <input
              type="number"
              min="1"
              step="1"
              value={form.maxStaff}
              onChange={e => setForm(f => ({ ...f, maxStaff: e.target.value }))}
              className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500"
              placeholder="Leave blank for unlimited"
            /></label>
          </div>
          {editingPlanId && (
            <div>
              <label className="block text-sm font-medium text-slate-700 mb-1">Plan status
              <select
                value={form.isActive ? 'active' : 'archived'}
                onChange={event => setForm(current => ({ ...current, isActive: event.target.value === 'active' }))}
                className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm"
              >
                <option value="active">Active — offered to new subscribers</option>
                <option value="archived">Archived — hidden from new subscribers</option>
              </select></label>
            </div>
          )}
          <div className="md:col-span-2">
            <label className="block text-sm font-medium text-slate-700 mb-1">Base bundles in this tier</label>
            <div className="border border-slate-200 rounded-lg p-3 grid grid-cols-1 md:grid-cols-2 gap-2">
              {bundles.map(bundle => (
                <label key={bundle.bundleKey} className="flex items-start gap-2 text-sm text-slate-700">
                  <input
                    type="checkbox"
                    checked={form.bundleKeys.includes(bundle.bundleKey)}
                    onChange={event => setForm(current => ({
                      ...current,
                      bundleKeys: event.target.checked
                        ? [...current.bundleKeys, bundle.bundleKey]
                        : current.bundleKeys.filter(key => key !== bundle.bundleKey),
                    }))}
                  />
                  <span><span className="font-medium">{bundle.displayName}</span><span className="block text-xs text-slate-500">{bundle.modules.filter(module => module.includedByDefault).length} default modules</span></span>
                </label>
              ))}
              {!bundles.length && <span className="text-xs text-slate-400">Run the configurable package migration to load base bundles.</span>}
            </div>
            <p className="mt-1 text-xs text-slate-500">The tier automatically includes modules marked default in each selected base. You can also include additional modules below.</p>
            <p className="mt-1 text-xs text-slate-500">
              Self-service add-ons from selected bundles: {offeredAddons.length ? offeredAddons.join(', ') : 'None'}
            </p>
          </div>
          <div className="md:col-span-2">
            <label className="block text-sm font-medium text-slate-700 mb-1">Additional modules included in this tier</label>
            <div className="max-h-48 overflow-auto border border-slate-200 rounded-lg p-2 grid grid-cols-1 md:grid-cols-2 gap-1">
              {modules.map(m => (
                <label key={m.moduleKey} className="flex items-center gap-2 text-xs text-slate-700">
                  <input type="checkbox" checked={form.moduleKeys.includes(m.moduleKey)} onChange={e => setForm(f => ({ ...f, moduleKeys: e.target.checked ? [...f.moduleKeys, m.moduleKey] : f.moduleKeys.filter(k => k !== m.moduleKey) }))} />
                  <span>{m.displayName}{m.isAddon ? ' (add-on)' : ''}</span>
                </label>
              ))}
              {!modules.length && <span className="text-xs text-slate-400">No modules loaded.</span>}
            </div>
          </div>
          <div className="md:col-span-2">
            <button
              type="submit"
              disabled={saving || form.bundleKeys.length === 0}
              className="px-4 py-2 bg-indigo-600 text-white text-sm font-medium rounded-lg hover:bg-indigo-700 disabled:opacity-50"
            >
              {saving ? 'Saving...' : editingPlanId ? 'Save plan changes' : 'Create package tier'}
            </button>
            {editingPlanId && (
              <button
                type="button"
                disabled={saving}
                onClick={() => {
                  setEditingPlanId(null);
                  setMessage(null);
                  setForm({
                    planKey: '', displayName: '', description: '', planType: 'paid', trialDays: '14', monthlyPrice: '', annualPrice: '',
                    discountType: 'none', discountValue: '', currency: '', maxVenues: '', maxStaff: '',
                    sortOrder: '', moduleKeys: [], bundleKeys: [], isActive: true,
                  });
                }}
                className="ml-2 px-4 py-2 border border-slate-200 text-slate-700 text-sm rounded-lg disabled:opacity-50"
              >
                Cancel edit
              </button>
            )}
          </div>
        </form>
      </div>

      {plans.length === 0 ? (
        <div className="bg-white rounded-xl border border-slate-200 p-8 text-center text-sm text-slate-400">
          No plans yet. Create your first subscription plan above.
        </div>
      ) : (
        <div className="bg-white rounded-xl border border-slate-200 overflow-hidden">
          <div className="p-5 border-b border-slate-200">
            <h3 className="text-lg font-semibold text-slate-800">Plan history</h3>
            <p className="text-sm text-slate-500 mt-1">All plans created by Platform Admin, including archived plans, with subscriber totals.</p>
          </div>
          <div className="overflow-x-auto">
            <table className="w-full min-w-[980px]">
              <thead className="bg-slate-50 border-b border-slate-200">
                <tr>
                  <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Plan</th>
                  <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Monthly / annual</th>
                  <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Discount</th>
                  <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Subscribers</th>
                  <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Created / updated</th>
                  <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Status</th>
                  <th className="text-right px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Actions</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {plans.map(plan => (
                  <tr key={plan.id} className="hover:bg-slate-50/50">
                    <td className="px-4 py-3">
                      <div className="font-medium text-sm text-slate-800">{plan.displayName}</div>
                      <code className="text-xs text-slate-500">{plan.planKey}</code>
                      <div className="mt-1 text-xs text-slate-600">
                        {plan.planType === 'free' ? 'Free · no expiration' : 'Paid package'}
                        {plan.trialDays != null && plan.trialDays > 0 ? ` · ${plan.trialDays}-day trial` : ''}
                      </div>
                      <div className="mt-1 text-xs text-slate-500">
                        Bases: {(plan.bundleKeys ?? []).map(key => bundles.find(bundle => bundle.bundleKey === key)?.displayName || key).join(', ') || 'None'}
                        {' · '}{(plan.moduleKeys ?? []).length} included modules
                      </div>
                      <div className="text-xs text-slate-500">
                        Add-ons: {[...new Set((plan.bundleKeys ?? []).flatMap(key =>
                          bundles.find(bundle => bundle.bundleKey === key)?.modules
                            .filter(module => !module.includedByDefault).map(module => module.displayName) ?? []))].join(', ') || 'None'}
                      </div>
                    </td>
                    <td className="px-4 py-3 text-sm text-slate-700">
                      <div>{plan.monthlyPrice == null ? 'Monthly price not configured' : `${plan.currency} ${plan.monthlyPrice.toFixed(2)} / month`}</div>
                      <div className="text-xs text-slate-500">{plan.annualPrice == null ? 'Annual unavailable' : `${plan.currency} ${plan.annualPrice.toFixed(2)} / year`}</div>
                    </td>
                    <td className="px-4 py-3 text-sm text-slate-700">
                      {plan.discountType === 'none' || plan.discountValue == null
                        ? '—'
                        : plan.discountType === 'percentage'
                          ? `${plan.discountValue}%`
                          : `${plan.currency} ${plan.discountValue.toFixed(2)} off`}
                    </td>
                    <td className="px-4 py-3 text-sm text-slate-700">
                      <div>{plan.activeSubscribers} active</div>
                      <div className="text-xs text-slate-500">{plan.totalSubscribers} total</div>
                    </td>
                    <td className="px-4 py-3 text-xs text-slate-600">
                      <div>Created {new Date(plan.createdAt).toLocaleDateString()}</div>
                      <div className="text-slate-400">Updated {new Date(plan.updatedAt).toLocaleDateString()}</div>
                    </td>
                    <td className="px-4 py-3">
                      <span className={`inline-flex px-2 py-0.5 text-xs rounded-full ${plan.isActive ? 'bg-emerald-50 text-emerald-700' : 'bg-slate-100 text-slate-600'}`}>
                        {plan.isActive ? 'Active' : 'Archived'}
                      </span>
                    </td>
                    <td className="px-4 py-3 text-right whitespace-nowrap">
                      <button type="button" disabled={saving} onClick={() => editPlan(plan)} className="px-2 py-1 text-sm text-indigo-700 hover:bg-indigo-50 rounded disabled:opacity-50">
                        {plan.isActive ? 'Edit' : 'Edit / restore'}
                      </button>
                      {plan.isActive && (
                        <button type="button" disabled={saving} onClick={() => void archivePlan(plan)} className="ml-1 px-2 py-1 text-sm text-red-700 hover:bg-red-50 rounded disabled:opacity-50">
                          Archive
                        </button>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}
    </div>
  );
}

function InvoicesTab({
  invoices,
  onReconcile,
}: {
  invoices: SubscriptionInvoice[];
  onReconcile: (invoice: SubscriptionInvoice, externalReference: string) => Promise<void>;
}) {
  const [externalReferences, setExternalReferences] = useState<Record<string, string>>({});
  const [reconcilingId, setReconcilingId] = useState<string | null>(null);
  const statusColors: Record<string, string> = {
    paid: 'bg-emerald-50 text-emerald-700',
    pending: 'bg-amber-50 text-amber-700',
    failed: 'bg-red-50 text-red-700',
    refunded: 'bg-slate-100 text-slate-600',
  };

  return (
    <div className="bg-white rounded-xl border border-slate-200 overflow-hidden">
      <div className="overflow-x-auto">
        <table className="w-full">
          <thead className="bg-slate-50 border-b border-slate-200">
            <tr>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Date</th>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Amount</th>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Status</th>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Method</th>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Reference</th>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Reconciliation</th>
              <th className="text-left px-4 py-3 text-xs font-semibold text-slate-500 uppercase">Notes</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {invoices.length === 0 ? (
              <tr>
                <td colSpan={7} className="px-4 py-8 text-center text-sm text-slate-400">
                  No invoices yet
                </td>
              </tr>
            ) : (
              invoices.map(inv => (
                <tr key={inv.id} className="hover:bg-slate-50/50">
                  <td className="px-4 py-3 text-sm text-slate-600">
                    {new Date(inv.createdAt).toLocaleDateString()}
                  </td>
                  <td className="px-4 py-3 text-sm font-semibold text-slate-700">
                    {inv.currency} {inv.amount.toFixed(2)}
                  </td>
                  <td className="px-4 py-3">
                    <span className={`inline-flex px-2 py-0.5 text-xs font-medium rounded-full ${statusColors[inv.status] || 'bg-slate-100 text-slate-600'}`}>
                      {inv.status}
                    </span>
                  </td>
                  <td className="px-4 py-3 text-sm text-slate-500">
                    {inv.paymentMethod || '-'}
                    {inv.paymentNetwork ? ` · ${inv.paymentNetwork}` : ''}
                    {inv.paymentPhone ? ` · ${inv.paymentPhone}` : ''}
                  </td>
                  <td className="px-4 py-3 text-xs text-slate-400 font-mono">
                    {inv.paymentReference || '-'}
                  </td>
                  <td className="px-4 py-3 text-xs text-slate-500">
                    {inv.manualReconciledAt
                      ? `Confirmed by ${inv.manualReconciledBy || 'Platform Admin'} · ${new Date(inv.manualReconciledAt).toLocaleString()}${inv.manualReconciliationReference ? ` · ${inv.manualReconciliationReference}` : ''}`
                      : inv.status === 'pending' && inv.gatewayConfigId
                        ? <div className="flex min-w-56 flex-col gap-2">
                            <input
                              className="rounded border border-slate-300 px-2 py-1 text-xs"
                              maxLength={120}
                              placeholder="External reference (optional)"
                              value={externalReferences[inv.id] ?? ''}
                              onChange={event => setExternalReferences(current => ({ ...current, [inv.id]: event.target.value }))}
                             aria-label="External reference (optional)"/>
                            <button
                              type="button"
                              className="self-start rounded bg-emerald-600 px-2 py-1 text-xs font-medium text-white disabled:opacity-50"
                              disabled={reconcilingId !== null}
                              onClick={async () => {
                                setReconcilingId(inv.id);
                                try {
                                  await onReconcile(inv, externalReferences[inv.id] ?? '');
                                } finally {
                                  setReconcilingId(null);
                                }
                              }}
                            >
                              {reconcilingId === inv.id ? 'Reconciling…' : 'Confirm receipt'}
                            </button>
                          </div>
                        : '-'}
                  </td>
                  <td className="px-4 py-3 text-xs text-slate-400">
                    {inv.failureReason || (inv.paidAt ? `Paid ${new Date(inv.paidAt).toLocaleDateString()}` : '-')}
                  </td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
}

function ModulesTab({ modules, bundles, plans, subscriptions, onChanged }: {
  modules: PlatformModuleCatalogItem[]; bundles: PlatformBundleCatalogItem[];
  plans: SubscriptionPlan[]; subscriptions: TenantSubscription[];
  onChanged: (resource: BillingResourceKey) => void;
}) {
  const headers = { 'Content-Type': 'application/json' };
  const [planId, setPlanId] = useState('');
  const [planModuleKeys, setPlanModuleKeys] = useState<string[]>([]);
  const [planBundleKeys, setPlanBundleKeys] = useState<string[]>([]);
  const [bundleKey, setBundleKey] = useState('');
  const [bundleSelections, setBundleSelections] = useState<Record<string, boolean>>({});
  const [tenantId, setTenantId] = useState('');
  const [addonModuleId, setAddonModuleId] = useState('');
  const [addonCycle, setAddonCycle] = useState<'monthly' | 'annual'>('monthly');
  const [tenantModuleSubs, setTenantModuleSubs] = useState<TenantModuleSubscriptionItem[]>([]);
  const [entitlements, setEntitlements] = useState<TenantEntitlementsResult | null>(null);
  const [usage, setUsage] = useState<TenantUsageSummaryItem[]>([]);
  const [tenantDetailsLoading, setTenantDetailsLoading] = useState(false);
  const [tenantDetailsError, setTenantDetailsError] = useState('');
  const [msg, setMsg] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [addonRequests, setAddonRequests] = useState<TenantAddonRequestItem[]>([]);
  const [priceDrafts, setPriceDrafts] = useState<Record<string, { monthly: string; annual: string; currency: string }>>({});
  const tenantDetailsVersion = useRef(0);
  const selectedTenantSubscription = subscriptions.find(subscription =>
    subscription.tenantId === tenantId && subscription.status === 'active');
  const selectedTenantPlan = subscriptions.find(subscription =>
    subscription.tenantId === tenantId
    && subscription.planKey === entitlements?.planKey
    && subscription.status === entitlements?.subscriptionStatus);

  useEffect(() => { if (plans[0] && !planId) setPlanId(plans[0].id); }, [plans, planId]);
  useEffect(() => {
    if (bundles[0] && !bundleKey) setBundleKey(bundles[0].bundleKey);
  }, [bundles, bundleKey]);
  useEffect(() => {
    const bundle = bundles.find(item => item.bundleKey === bundleKey);
    if (!bundle) return;
    const configured = new Map(bundle.modules.map(module => [module.moduleKey, module.includedByDefault]));
    setBundleSelections(Object.fromEntries(modules.filter(module => module.isActive)
      .map(module => [module.moduleKey, configured.get(module.moduleKey) ?? false])));
  }, [bundleKey, bundles, modules]);
  useEffect(() => {
    const plan = plans.find(item => item.id === planId);
    const baseModuleKeys = new Set((plan?.bundleKeys ?? []).flatMap(key =>
      bundles.find(bundle => bundle.bundleKey === key)?.modules
        .filter(module => module.includedByDefault).map(module => module.moduleKey) ?? []));
    setPlanModuleKeys((plan?.moduleKeys ?? []).filter(key => !baseModuleKeys.has(key)));
    setPlanBundleKeys(plan?.bundleKeys ?? []);
  }, [planId, plans, bundles]);
  useEffect(() => { if (subscriptions[0] && !tenantId) setTenantId(subscriptions[0].tenantId); }, [subscriptions, tenantId]);
  useEffect(() => {
    let active = true;
    void api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/addon-requests`, { headers })
      .then(async response => {
        if (!response.ok) throw new Error(`Could not load add-on requests (${response.status}).`);
        return response.json() as Promise<TenantAddonRequestItem[]>;
      })
      .then(items => { if (active) setAddonRequests(items); })
      .catch(error => { if (active) setMsg(error instanceof Error ? error.message : 'Could not load add-on requests.'); });
    return () => { active = false; };
  }, []);

  const loadTenantDetails = async (tid: string) => {
    const version = ++tenantDetailsVersion.current;
    if (!tid) {
      setTenantModuleSubs([]);
      setEntitlements(null);
      setUsage([]);
      setTenantDetailsError('');
      setTenantDetailsLoading(false);
      return;
    }
    setTenantDetailsLoading(true);
    setTenantDetailsError('');
    const fetchTenantData = async <T,>(path: string, label: string): Promise<T> => {
      const response = await api.fetchRaw(`${API_BASE}${path}`, { headers });
      if (!response.ok) throw new Error(`${label} (${response.status}).`);
      return response.json() as Promise<T>;
    };
    const results = await Promise.allSettled([
      fetchTenantData<TenantEntitlementsResult>(`/platform-admin/subscriptions/tenants/${tid}/entitlements`, 'Could not load tenant entitlements'),
      fetchTenantData<TenantUsageSummaryItem[]>(`/platform-admin/subscriptions/tenants/${tid}/usage`, 'Could not load tenant usage'),
      fetchTenantData<TenantModuleSubscriptionItem[]>(`/platform-admin/subscriptions/tenants/${tid}/module-subscriptions`, 'Could not load tenant module subscriptions'),
    ]);
    if (version !== tenantDetailsVersion.current) return;
    const failures: string[] = [];
    if (results[0]?.status === 'fulfilled') setEntitlements(results[0].value);
    else failures.push(results[0]?.reason instanceof Error ? results[0].reason.message : 'Could not load tenant entitlements.');
    if (results[1]?.status === 'fulfilled') setUsage(results[1].value);
    else failures.push(results[1]?.reason instanceof Error ? results[1].reason.message : 'Could not load tenant usage.');
    if (results[2]?.status === 'fulfilled') setTenantModuleSubs(results[2].value);
    else failures.push(results[2]?.reason instanceof Error ? results[2].reason.message : 'Could not load tenant module subscriptions.');
    setTenantDetailsError(failures.join('\n'));
    setTenantDetailsLoading(false);
  };
  useEffect(() => {
    void loadTenantDetails(tenantId);
    return () => { tenantDetailsVersion.current += 1; };
  }, [tenantId]);

  const savePlanModules = async () => {
    if (!planId) return; setBusy(true); setMsg(null);
    const res = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/plans/${planId}/entitlements`, {
      method: 'PUT', headers, body: JSON.stringify({ moduleKeys: planModuleKeys, bundleKeys: planBundleKeys }),
    });
    if (!res.ok) {
      const data = await res.json().catch(() => ({}));
      setMsg(`Error: ${data.error || res.status}`);
      setBusy(false);
      return;
    }
    setMsg('Plan entitlements updated.');
    setBusy(false);
    onChanged('plans');
  };
  const saveBundleModules = async () => {
    if (!bundleKey) return;
    setBusy(true);
    setMsg(null);
    try {
      const response = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/bundles/${encodeURIComponent(bundleKey)}/modules`, {
        method: 'PUT',
        headers,
        body: JSON.stringify({
          modules: modules.filter(module => module.isActive).map(module => ({
            moduleKey: module.moduleKey,
            includedByDefault: bundleSelections[module.moduleKey] ?? false,
          })),
        }),
      });
      const data = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(data.error || `Could not save bundle modules (${response.status}).`);
      setMsg(`${bundles.find(bundle => bundle.bundleKey === bundleKey)?.displayName || bundleKey} services updated.`);
      onChanged('bundles');
    } catch (error) {
      setMsg(`Error: ${error instanceof Error ? error.message : 'Could not save bundle modules.'}`);
    } finally {
      setBusy(false);
    }
  };
  const reviewAddonRequest = async (requestId: string, approve: boolean) => {
    setBusy(true);
    setMsg(null);
    try {
      const response = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/addon-requests/${requestId}/review`, {
        method: 'POST', headers, body: JSON.stringify({ approve }),
      });
      const data = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(data.error || `Could not review add-on request (${response.status}).`);
      setMsg(data.message || 'Add-on request reviewed.');
      const requestsResponse = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/addon-requests`, { headers });
      if (!requestsResponse.ok) throw new Error(`Could not refresh add-on requests (${requestsResponse.status}).`);
      setAddonRequests(await requestsResponse.json());
      onChanged('subscriptions');
    } catch (error) {
      setMsg(`Error: ${error instanceof Error ? error.message : 'Could not review add-on request.'}`);
    } finally {
      setBusy(false);
    }
  };
  const assignAddon = async () => {
    if (!tenantId || !addonModuleId) return; setBusy(true); setMsg(null);
    const moduleKey = modules.find(module => module.id === addonModuleId)?.moduleKey;
    if (!moduleKey) {
      setMsg('Error: selected module was not found.');
      setBusy(false);
      return;
    }
    try {
      const res = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/tenants/${tenantId}/module-subscriptions`, {
        method: 'PUT',
        headers,
        body: JSON.stringify({ moduleKey, billingCycle: selectedTenantSubscription?.billingCycle ?? addonCycle, source: 'addon' }),
      });
      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || `Request failed (${res.status})`);
      }
      setMsg('Tenant module add-on scheduled for the next billing period.');
      onChanged('subscriptions');
      await loadTenantDetails(tenantId);
    } catch (error) {
      setMsg(`Error: ${error instanceof Error ? error.message : 'Could not schedule tenant module add-on.'}`);
    } finally {
      setBusy(false);
    }
  };
  const updatePriceDraft = (
    module: PlatformModuleCatalogItem,
    field: 'monthly' | 'annual' | 'currency',
    value: string,
  ) => {
    setPriceDrafts(current => ({
      ...current,
      [module.id]: {
        monthly: current[module.id]?.monthly ?? (module.defaultMonthlyPrice == null ? '' : String(module.defaultMonthlyPrice)),
        annual: current[module.id]?.annual ?? (module.defaultAnnualPrice == null ? '' : String(module.defaultAnnualPrice)),
        currency: current[module.id]?.currency ?? module.currency,
        [field]: value,
      },
    }));
  };
  const saveModulePricing = async (module: PlatformModuleCatalogItem) => {
    const draft = priceDrafts[module.id] ?? {
      monthly: module.defaultMonthlyPrice == null ? '' : String(module.defaultMonthlyPrice),
      annual: module.defaultAnnualPrice == null ? '' : String(module.defaultAnnualPrice),
      currency: module.currency,
    };
    const monthlyPrice = draft.monthly.trim() === '' ? null : Number(draft.monthly);
    const annualPrice = draft.annual.trim() === '' ? null : Number(draft.annual);
    if ((monthlyPrice != null && (!Number.isFinite(monthlyPrice) || monthlyPrice < 0))
      || (annualPrice != null && (!Number.isFinite(annualPrice) || annualPrice < 0))) {
      setMsg('Error: prices must be zero or greater.');
      return;
    }

    setBusy(true);
    setMsg(null);
    try {
      const response = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/modules/${module.id}/pricing`, {
        method: 'PUT',
        headers,
        body: JSON.stringify({ monthlyPrice, annualPrice, currency: draft.currency }),
      });
      const data = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(data.error || `Could not save module pricing (${response.status}).`);
      setMsg(`${module.displayName} pricing saved. Existing subscriptions retain their agreed amount.`);
      onChanged('modules');
    } catch (error) {
      setMsg(`Error: ${error instanceof Error ? error.message : 'Could not save module pricing.'}`);
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="space-y-6">
      {msg && <div role={msg.startsWith('Error') ? 'alert' : 'status'} className={`p-3 rounded-lg text-sm ${msg.startsWith('Error') ? 'bg-red-50 text-red-700' : 'bg-emerald-50 text-emerald-700'}`}>{msg}</div>}
      {tenantDetailsLoading && <p role="status" className="text-sm text-slate-500">Loading selected tenant details…</p>}
      {tenantDetailsError && <div role="alert" className="rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-700"><p className="whitespace-pre-wrap">{tenantDetailsError}</p><button type="button" className="mt-2 font-medium underline" disabled={tenantDetailsLoading} onClick={() => void loadTenantDetails(tenantId)}>Retry tenant details</button></div>}
      <div className="bg-white rounded-xl border border-slate-200 p-6">
        <h3 className="text-lg font-semibold text-slate-800">Module catalog</h3>
        <p className="text-sm text-slate-500 mb-4">DB-backed modules/add-ons seeded from the billing matrix. Usage is tracked/reported; base/add-on charges only.</p>
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead className="bg-slate-50 border-b border-slate-200"><tr><th className="text-left px-3 py-2">Module</th><th className="text-left px-3 py-2">Category / type</th><th className="text-left px-3 py-2">Monthly</th><th className="text-left px-3 py-2">Annual</th><th className="text-left px-3 py-2">Currency</th><th className="text-left px-3 py-2">Usage unit</th><th className="text-right px-3 py-2">Action</th></tr></thead>
            <tbody className="divide-y divide-slate-100">
              {modules.map(module => {
                const draft = priceDrafts[module.id] ?? {
                  monthly: module.defaultMonthlyPrice == null ? '' : String(module.defaultMonthlyPrice),
                  annual: module.defaultAnnualPrice == null ? '' : String(module.defaultAnnualPrice),
                  currency: module.currency,
                };
                return (
                  <tr key={module.id}>
                    <td className="px-3 py-2"><div className="font-medium text-slate-800">{module.displayName}</div><div className="text-xs text-slate-400">{module.moduleKey}</div></td>
                    <td className="px-3 py-2 text-slate-600">{module.category} · {module.isAddon ? 'Add-on' : 'Core'}</td>
                    <td className="px-3 py-2"><input aria-label={`Monthly price for ${module.displayName}`} className="w-28 rounded border border-slate-300 px-2 py-1" type="number" min="0" step="0.01" value={draft.monthly} onChange={event => updatePriceDraft(module, 'monthly', event.target.value)} /></td>
                    <td className="px-3 py-2"><input aria-label={`Annual price for ${module.displayName}`} className="w-28 rounded border border-slate-300 px-2 py-1" type="number" min="0" step="0.01" value={draft.annual} onChange={event => updatePriceDraft(module, 'annual', event.target.value)} /></td>
                    <td className="px-3 py-2"><input aria-label={`Currency for ${module.displayName}`} className="w-20 rounded border border-slate-300 px-2 py-1 uppercase" maxLength={3} value={draft.currency} onChange={event => updatePriceDraft(module, 'currency', event.target.value)} /></td>
                    <td className="px-3 py-2">{module.usageUnit || '—'}</td>
                    <td className="px-3 py-2 text-right"><button type="button" disabled={busy} onClick={() => void saveModulePricing(module)} className="rounded bg-indigo-600 px-3 py-1.5 text-xs font-medium text-white disabled:opacity-50">{busy ? 'Saving…' : 'Save'}</button></td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </div>

      <div className="bg-white rounded-xl border border-slate-200 p-6 space-y-4">
        <div>
          <h3 className="text-lg font-semibold text-slate-800">Base bundle services</h3>
          <p className="text-sm text-slate-500">For each base, classify every active module as included by default or available as an add-on.</p>
        </div>
        <div className="flex flex-wrap items-center gap-3">
          <label className="text-sm font-medium text-slate-700">
            Base bundle
            <select className="ml-2 px-3 py-2 border border-slate-200 rounded-lg text-sm" value={bundleKey} onChange={event => setBundleKey(event.target.value)}>
              {bundles.map(bundle => <option key={bundle.bundleKey} value={bundle.bundleKey}>{bundle.displayName}</option>)}
            </select>
          </label>
          <button type="button" disabled={busy || !bundleKey} onClick={() => void saveBundleModules()} className="px-3 py-2 bg-indigo-600 text-white text-sm rounded-lg disabled:opacity-50">Save bundle services</button>
        </div>
        {!bundles.length ? <p className="text-sm text-amber-700">Run migration 109 to create SPOT, LOUNGE, RESTAURANT, and HOTEL base bundles.</p> : (
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead className="bg-slate-50 border-b border-slate-200"><tr><th className="text-left px-3 py-2">Service / module</th><th className="text-left px-3 py-2">Category</th><th className="text-left px-3 py-2">Monthly add-on price</th><th className="text-left px-3 py-2">Package treatment</th></tr></thead>
              <tbody className="divide-y divide-slate-100">
                {modules.filter(module => module.isActive).map(module => (
                  <tr key={module.moduleKey}>
                    <td className="px-3 py-2"><div className="font-medium">{module.displayName}</div><div className="text-xs text-slate-400">{module.moduleKey}</div></td>
                    <td className="px-3 py-2 text-slate-600">{module.category}</td>
                    <td className="px-3 py-2">{module.defaultMonthlyPrice == null ? '—' : `${module.currency} ${module.defaultMonthlyPrice}`}</td>
                    <td className="px-3 py-2">
                      <select
                        aria-label={`Bundle inclusion for ${module.displayName}`}
                        className="px-2 py-1 border border-slate-200 rounded-md"
                        value={bundleSelections[module.moduleKey] ? 'included' : 'addon'}
                        onChange={event => setBundleSelections(current => ({
                          ...current, [module.moduleKey]: event.target.value === 'included',
                        }))}
                      >
                        <option value="included">Included by default</option>
                        <option value="addon">Available as an add-on</option>
                      </select>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      <div className="bg-white rounded-xl border border-slate-200 p-6 space-y-4">
        <h3 className="text-lg font-semibold text-slate-800">Plan entitlements</h3>
        <p className="text-sm text-slate-500">Build a named tier from one or more base bundles; their default modules are included automatically.</p>
        <div className="flex gap-3 items-center">
          <select className="px-3 py-2 border border-slate-200 rounded-lg text-sm" value={planId} onChange={e => setPlanId(e.target.value)} aria-label="Plan ID">
            {plans.map(p => <option key={p.id} value={p.id}>{p.displayName} ({p.planKey})</option>)}
          </select>
          <button disabled={busy || !planId} onClick={savePlanModules} className="px-3 py-2 bg-indigo-600 text-white text-sm rounded-lg disabled:opacity-50">Save plan modules</button>
        </div>
        <div className="border border-slate-200 rounded-lg p-3 grid grid-cols-1 md:grid-cols-2 gap-2">
          {bundles.map(bundle => (
            <label key={bundle.bundleKey} className="flex items-start gap-2 text-sm text-slate-700">
              <input
                type="checkbox"
                checked={planBundleKeys.includes(bundle.bundleKey)}
                onChange={event => setPlanBundleKeys(current => event.target.checked
                  ? [...current, bundle.bundleKey]
                  : current.filter(key => key !== bundle.bundleKey))}
              />
              <span><span className="font-medium">{bundle.displayName}</span><span className="block text-xs text-slate-500">{bundle.modules.filter(module => module.includedByDefault).length} default services</span></span>
            </label>
          ))}
          {!bundles.length && <span className="text-xs text-amber-700">No active base bundles loaded.</span>}
        </div>
        <div className="max-h-56 overflow-auto border border-slate-200 rounded-lg p-2 grid grid-cols-1 md:grid-cols-2 gap-1">
          {modules.map(m => (
            <label key={m.moduleKey} className="flex items-center gap-2 text-xs text-slate-700">
              {(() => {
                const isDefault = planBundleKeys.some(key => bundles.find(bundle => bundle.bundleKey === key)
                  ?.modules.some(module => module.moduleKey === m.moduleKey && module.includedByDefault));
                return <input type="checkbox" checked={isDefault || planModuleKeys.includes(m.moduleKey)} disabled={isDefault}
                  onChange={e => setPlanModuleKeys(prev => e.target.checked ? [...prev, m.moduleKey] : prev.filter(k => k !== m.moduleKey))} />;
              })()}
              <span>{m.displayName}{planBundleKeys.some(key => bundles.find(bundle => bundle.bundleKey === key)?.modules.some(module => module.moduleKey === m.moduleKey && module.includedByDefault)) ? ' · base default' : ''}</span>
            </label>
          ))}
        </div>
      </div>

      <div className="bg-white rounded-xl border border-slate-200 p-6 space-y-4">
        <h3 className="text-lg font-semibold text-slate-800">Tenant add-on requests</h3>
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead className="bg-slate-50"><tr><th className="text-left px-3 py-2">Tenant</th><th className="text-left px-3 py-2">Requested module</th><th className="text-left px-3 py-2">Reason</th><th className="text-left px-3 py-2">Status</th><th className="text-left px-3 py-2">Actions</th></tr></thead>
            <tbody className="divide-y divide-slate-100">
              {addonRequests.map(request => (
                <tr key={request.id}>
                  <td className="px-3 py-2">{request.tenantName}</td>
                  <td className="px-3 py-2">{request.moduleName}</td>
                  <td className="px-3 py-2">{request.reason || '—'}</td>
                  <td className="px-3 py-2 capitalize">{request.status}</td>
                  <td className="px-3 py-2">{request.status === 'pending' && <div className="flex gap-3"><button type="button" disabled={busy} className="text-emerald-700 hover:underline" onClick={() => void reviewAddonRequest(request.id, true)}>Approve</button><button type="button" disabled={busy} className="text-red-700 hover:underline" onClick={() => void reviewAddonRequest(request.id, false)}>Decline</button></div>}</td>
                </tr>
              ))}
              {!addonRequests.length && <tr><td className="px-3 py-3 text-slate-400" colSpan={5}>No add-on requests.</td></tr>}
            </tbody>
          </table>
        </div>
      </div>

      <div className="bg-white rounded-xl border border-slate-200 p-6 space-y-4">
        <h3 className="text-lg font-semibold text-slate-800">Tenant add-ons & entitlements</h3>
        <div className="grid grid-cols-1 md:grid-cols-4 gap-3">
          <select className="px-3 py-2 border border-slate-200 rounded-lg text-sm" value={tenantId} onChange={e => setTenantId(e.target.value)} aria-label="Tenant ID">
            <option value="">Select tenant</option>
            {subscriptions.map(s => <option key={s.tenantId} value={s.tenantId}>{s.tenantName}</option>)}
          </select>
          <select className="px-3 py-2 border border-slate-200 rounded-lg text-sm" value={addonModuleId} onChange={e => setAddonModuleId(e.target.value)} aria-label="Add-on module">
            <option value="">Select add-on module</option>
            {modules.filter(m => m.isAddon).map(m => <option key={m.id} value={m.id}>{m.displayName}</option>)}
          </select>
          <select className="px-3 py-2 border border-slate-200 rounded-lg text-sm" value={selectedTenantSubscription?.billingCycle ?? addonCycle} disabled={!!selectedTenantSubscription} onChange={e => setAddonCycle(e.target.value as 'monthly' | 'annual')} aria-label="Billing Cycle addon Cycle">
            <option value="monthly">Monthly</option><option value="annual">Annual</option>
          </select>
          <button disabled={busy || !tenantId || !addonModuleId} onClick={assignAddon} className="px-3 py-2 bg-indigo-600 text-white text-sm rounded-lg disabled:opacity-50">Assign add-on</button>
        </div>
        {entitlements && (
          <div className="text-sm text-slate-600">
            Plan: <b>{selectedTenantPlan?.planName || entitlements.planKey || '—'}</b>
            {selectedTenantPlan && <span> · Key: <b>{selectedTenantPlan.planKey}</b></span>}
            {' · Status: '}<b>{entitlements.subscriptionStatus || '—'}</b>
            {entitlements.legacyAllowAll && <span className="ml-2 text-amber-700">(legacy allow-all)</span>}
          </div>
        )}
        <div className="flex flex-wrap gap-2">
          {(entitlements?.entitlements ?? []).map(e => <span key={`${e.moduleKey}-${e.source}`} className="px-2 py-1 text-xs rounded-full bg-slate-100 text-slate-700">{e.displayName} · {e.source}</span>)}
        </div>
        <div>
          <h4 className="text-sm font-medium text-slate-700 mb-2">Tenant module subscriptions</h4>
          <div className="overflow-x-auto">
            <table className="w-full text-sm"><thead className="bg-slate-50"><tr><th className="text-left px-3 py-2">Tenant</th><th className="text-left px-3 py-2">Module</th><th className="text-left px-3 py-2">Status</th><th className="text-left px-3 py-2">Cycle</th></tr></thead>
              <tbody className="divide-y divide-slate-100">{tenantModuleSubs.filter(x => !tenantId || x.tenantId === tenantId).map(x => <tr key={x.id}><td className="px-3 py-2">{subscriptions.find(s => s.tenantId === x.tenantId)?.tenantName || x.tenantId}</td><td className="px-3 py-2">{x.moduleName}</td><td className="px-3 py-2">{x.status}</td><td className="px-3 py-2">{x.billingCycle}</td></tr>)}</tbody>
            </table>
          </div>
        </div>
        <div>
          <h4 className="text-sm font-medium text-slate-700 mb-2">Usage (tracked/reported, not auto-charged)</h4>
          <div className="overflow-x-auto">
            <table className="w-full text-sm"><thead className="bg-slate-50"><tr><th className="text-left px-3 py-2">Meter</th><th className="text-left px-3 py-2">Qty</th><th className="text-left px-3 py-2">Unit</th><th className="text-left px-3 py-2">Aggregation</th></tr></thead>
              <tbody className="divide-y divide-slate-100">{usage.map(u => <tr key={u.meterKey}><td className="px-3 py-2">{u.displayName}</td><td className="px-3 py-2">{u.quantity}</td><td className="px-3 py-2">{u.unit}</td><td className="px-3 py-2">{u.aggregation}</td></tr>)}{!usage.length && <tr><td className="px-3 py-2 text-slate-400" colSpan={4}>No usage recorded.</td></tr>}</tbody>
            </table>
          </div>
        </div>
      </div>
    </div>
  );
}

function BillingConfigTab({
  config,
  settlementConfig,
  readOnly,
  onSaved,
  onBeneficiarySaved,
}: {
  config: PlatformBillingConfig | null;
  settlementConfig: PlatformSettlementConfig | null;
  readOnly: boolean;
  onSaved: () => void;
  onBeneficiarySaved: (config: PlatformSettlementConfig) => void;
}) {
  const [form, setForm] = useState({
    provider: (config?.provider || 'eganow') as 'eganow' | 'hubtel' | 'paystack',
    apiBaseUrl: config?.apiBaseUrl || '',
    apiUsername: config?.apiUsername || '',
    apiPassword: '',
    merchantCode: config?.merchantCode || '',
    webhookUrl: config?.webhookUrl || '',
    strictModuleEntitlementEnforcement: config?.strictModuleEntitlementEnforcement ?? false,
    entitlementUiMode: (config?.entitlementUiMode || 'hide') as 'hide' | 'lock',
    usageBillingMode: (config?.usageBillingMode || 'tracked_only') as 'tracked_only' | 'bill_overage',
    publicStorefrontBypass: config?.publicStorefrontBypass ?? true,
    payoutXAuth: '',
  });
  const [beneficiaryForm, setBeneficiaryForm] = useState({
    payoutPartnerCode: settlementConfig?.payoutPartnerCode || config?.payoutPartnerCode || '',
    payoutPartnerName: settlementConfig?.payoutPartnerName || '',
    payoutAccountType: (settlementConfig?.payoutAccountType || config?.payoutAccountType || 'momo') as 'bank' | 'momo',
    payoutAccountName: settlementConfig?.payoutAccountName || config?.payoutAccountName || '',
    payoutAccountNumber: '',
    settlementMode: (settlementConfig?.settlementMode || config?.settlementMode || 'accumulate') as 'immediate' | 'accumulate',
  });
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [savingBeneficiary, setSavingBeneficiary] = useState(false);
  const [beneficiaryMessage, setBeneficiaryMessage] = useState<string | null>(null);

  const [payoutPartners, setPayoutPartners] = useState<{ paypartnerCode: string; transType: string; name: string | null }[]>([]);
  const [payoutPartnersError, setPayoutPartnersError] = useState('');
  const isEganow = form.provider === 'eganow';
  const isHubtel = form.provider === 'hubtel';
  const selectedProviderConfigured = config?.provider.toLowerCase() === form.provider;

  useEffect(() => {
    if (config) {
      setForm(f => ({
        ...f,
        provider: (config.provider.toLowerCase() as 'eganow' | 'hubtel' | 'paystack'),
        apiBaseUrl: config.apiBaseUrl || '',
        apiUsername: config.apiUsername,
        merchantCode: config.merchantCode,
        webhookUrl: config.webhookUrl || '',
        strictModuleEntitlementEnforcement: config.strictModuleEntitlementEnforcement ?? false,
        entitlementUiMode: config.entitlementUiMode || 'hide',
        usageBillingMode: config.usageBillingMode || 'tracked_only',
        publicStorefrontBypass: config.publicStorefrontBypass ?? true,
      }));
    }
  }, [config]);

  useEffect(() => {
    setBeneficiaryForm(current => ({
      ...current,
      payoutPartnerCode: settlementConfig?.payoutPartnerCode || config?.payoutPartnerCode || '',
      payoutPartnerName: settlementConfig?.payoutPartnerName || '',
      payoutAccountType: settlementConfig?.payoutAccountType || config?.payoutAccountType || 'momo',
      payoutAccountName: settlementConfig?.payoutAccountName || config?.payoutAccountName || '',
      settlementMode: settlementConfig?.settlementMode || config?.settlementMode || 'accumulate',
    }));
  }, [config, settlementConfig]);

  useEffect(() => {
    if (!selectedProviderConfigured || !config?.hasApiPassword) {
      setPayoutPartners([]);
      setPayoutPartnersError('');
      return;
    }
    let active = true;
    api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/billing-config/payout-partners`, {
    })
      .then(async response => {
        const data = await response.json().catch(() => ({}));
        if (!response.ok) throw new Error(data.error || data.message || `Could not load ${form.provider} payout partners.`);
        return data as { paypartnerCode: string; transType: string; name: string | null }[];
      })
      .then(items => { if (active) setPayoutPartners(items); })
      .catch(err => { if (active) setPayoutPartnersError(err instanceof Error ? err.message : 'Could not load payout partners.'); });
    return () => { active = false; };
  }, [config?.hasApiPassword, config?.provider, form.provider, selectedProviderConfigured]);

  async function handleSave(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true);
    setMessage(null);

    try {
      const headers = { 'Content-Type': 'application/json' };
      const res = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/billing-config`, {
        method: 'PUT',
        headers,
        body: JSON.stringify(form),
      });
      const data = await res.json().catch(() => null);
      if (!res.ok) {
        const error = data?.error || data?.message
          || (res.status === 403
            ? 'Your platform-admin role cannot change billing configuration. Ask a Super Admin or Admin for access.'
            : `Request failed (${res.status}).`);
        setMessage(`Error: ${error}`);
        return;
      }
      setMessage('Billing configuration saved successfully');
      onSaved();
    } catch (error) {
      setMessage(`Error: ${error instanceof Error ? error.message : 'Could not save billing configuration.'}`);
    } finally {
      setSaving(false);
    }
  }

  async function handleSaveBeneficiary(e: React.FormEvent) {
    e.preventDefault();
    setSavingBeneficiary(true);
    setBeneficiaryMessage(null);
    try {
      const response = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/billing-config/beneficiary`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(beneficiaryForm),
      });
      const data = await response.json().catch(() => ({}));
      if (!response.ok)
        throw new Error(data.error || data.message || (response.status === 403
          ? 'Your platform-admin role cannot change billing configuration. Ask a Super Admin or Admin for access.'
          : `Could not save platform beneficiary (request failed with status ${response.status}).`));
      onBeneficiarySaved(data as PlatformSettlementConfig);
      setBeneficiaryForm(current => ({ ...current, payoutAccountNumber: '' }));
      setBeneficiaryMessage('Platform beneficiary and settlement settings saved.');
    } catch (error) {
      setBeneficiaryMessage(`Error: ${error instanceof Error ? error.message : 'Could not save platform beneficiary.'}`);
    } finally {
      setSavingBeneficiary(false);
    }
  }

  return (
    <div className="max-w-3xl space-y-6">
      {readOnly && (
        <div role="status" className="rounded-lg border border-amber-200 bg-amber-50 p-4 text-sm text-amber-800">
          This platform-admin account is read-only. Ask a Super Admin or Admin to change billing configuration.
        </div>
      )}
      <form onSubmit={handleSaveBeneficiary} className="bg-white rounded-xl border border-slate-200 p-6 space-y-5">
        <fieldset disabled={readOnly} className="min-w-0 space-y-5 border-0 p-0">
        <div>
          <h3 className="text-lg font-semibold text-slate-800">Platform Beneficiary &amp; Settlement</h3>
          <p className="mt-1 text-sm text-slate-500">
            Subscription charges use the active platform payment API and each tenant’s external debit account. This beneficiary is separate: it is the destination for platform payouts and settlement after funds reach the platform Collection account.
          </p>
        </div>
        <div className="grid gap-4 md:grid-cols-2">
          <label className="block text-sm font-medium text-slate-700">
            Settlement timing
            <select
              value={beneficiaryForm.settlementMode}
              onChange={event => setBeneficiaryForm(current => ({
                ...current,
                settlementMode: event.target.value as 'immediate' | 'accumulate',
              }))}
              className="mt-1 w-full px-3 py-2 border border-slate-200 rounded-lg text-sm"
            >
              <option value="immediate">Transfer and pay out each confirmed subscription collection</option>
              <option value="accumulate">Accumulate in Collection until manual transfer/payout</option>
            </select>
          </label>
          <label className="block text-sm font-medium text-slate-700">
            Beneficiary account type
            <select
              value={beneficiaryForm.payoutAccountType}
              onChange={event => setBeneficiaryForm(current => ({
                ...current,
                payoutAccountType: event.target.value as 'bank' | 'momo',
                payoutPartnerCode: '',
                payoutPartnerName: '',
              }))}
              className="mt-1 w-full px-3 py-2 border border-slate-200 rounded-lg text-sm"
            >
              <option value="momo">Mobile money</option>
              <option value="bank">Bank</option>
            </select>
          </label>
          <label className="block text-sm font-medium text-slate-700">
            Bank or mobile-money partner code
            <input
              list="platform-payout-partners"
              value={beneficiaryForm.payoutPartnerCode}
              onChange={event => {
                const code = event.target.value;
                const match = payoutPartners.find(partner => partner.paypartnerCode === code);
                setBeneficiaryForm(current => ({
                  ...current,
                  payoutPartnerCode: code,
                  payoutPartnerName: match?.name || '',
                }));
              }}
              maxLength={100}
              className="mt-1 w-full px-3 py-2 border border-slate-200 rounded-lg text-sm"
              placeholder="For example, MTNGH"
              autoComplete="off"
            />
            <datalist id="platform-payout-partners">
              {payoutPartners
                .filter(partner => partner.transType.toLowerCase() === beneficiaryForm.payoutAccountType)
                .map(partner => (
                  <option key={partner.paypartnerCode} value={partner.paypartnerCode}>
                    {partner.name || partner.paypartnerCode}
                  </option>
                ))}
            </datalist>
          </label>
          <label className="block text-sm font-medium text-slate-700">
            Partner name
            <input
              value={beneficiaryForm.payoutPartnerName}
              onChange={event => setBeneficiaryForm(current => ({
                ...current,
                payoutPartnerName: event.target.value,
              }))}
              maxLength={120}
              className="mt-1 w-full px-3 py-2 border border-slate-200 rounded-lg text-sm"
              placeholder="For example, MTN Ghana"
            />
          </label>
          <label className="block text-sm font-medium text-slate-700">
            Beneficiary account holder
            <input
              value={beneficiaryForm.payoutAccountName}
              onChange={event => setBeneficiaryForm(current => ({
                ...current,
                payoutAccountName: event.target.value,
              }))}
              maxLength={120}
              className="mt-1 w-full px-3 py-2 border border-slate-200 rounded-lg text-sm"
            />
          </label>
          <label className="block text-sm font-medium text-slate-700">
            Beneficiary bank account / MoMo number
            <input
              value={beneficiaryForm.payoutAccountNumber}
              onChange={event => setBeneficiaryForm(current => ({
                ...current,
                payoutAccountNumber: event.target.value,
              }))}
              autoComplete="off"
              className="mt-1 w-full px-3 py-2 border border-slate-200 rounded-lg text-sm"
              placeholder={settlementConfig?.payoutAccountNumberMasked
                ? `Saved ${settlementConfig.payoutAccountNumberMasked} - leave blank to keep`
                : 'Enter account number'}
              required={!settlementConfig?.payoutAccountNumberMasked}
            />
          </label>
          <div className="text-sm text-slate-600">
            Saved destination
            <p className="mt-1">
              {settlementConfig?.payoutAccountName
                ? `${settlementConfig.payoutAccountName} · ${settlementConfig.payoutAccountNumberMasked} · ${settlementConfig.payoutPartnerCode}`
                : 'Not configured'}
            </p>
          </div>
        </div>
        {!selectedProviderConfigured && (
          <p className="text-xs text-slate-500">
            You can save the beneficiary before provider credentials. Enter the exact partner code and provider-reported partner name; the destination is resolved against each tenant’s configured payout provider.
          </p>
        )}
        {payoutPartnersError && (
          <p role="alert" className="text-xs text-amber-700">{payoutPartnersError}</p>
        )}
        {beneficiaryMessage && (
          <div role={beneficiaryMessage.startsWith('Error') ? 'alert' : 'status'}
            className={`p-3 rounded-lg text-sm ${beneficiaryMessage.startsWith('Error') ? 'bg-red-50 text-red-700' : 'bg-emerald-50 text-emerald-700'}`}>
            {beneficiaryMessage}
          </div>
        )}
        <p className="text-xs text-slate-500">
          Account numbers are encrypted at rest and shown only as a mask. Immediate mode uses the platform provider’s payout service; accumulate mode leaves subscription revenue in Collection for manual payout.
        </p>
        <button type="submit" disabled={savingBeneficiary || readOnly} className="px-4 py-2 bg-indigo-600 text-white text-sm font-medium rounded-lg hover:bg-indigo-700 disabled:opacity-50">
          {savingBeneficiary ? 'Saving beneficiary...' : 'Save beneficiary & settlement'}
        </button>
        </fieldset>
      </form>

      <div className="flex items-center gap-3">
        <div className="w-10 h-10 bg-indigo-50 rounded-lg flex items-center justify-center">
          <Settings size={20} className="text-indigo-600" />
        </div>
        <div>
          <h3 className="text-lg font-semibold text-slate-800">Platform {form.provider} payment configuration</h3>
          <p className="text-sm text-slate-500">One provider and its own credentials are used for both collections and payouts.</p>
        </div>
      </div>

      {message && (
        <div className={`p-3 rounded-lg text-sm ${message.startsWith('Error') ? 'bg-red-50 text-red-700' : 'bg-emerald-50 text-emerald-700'}`}>
          {message}
        </div>
      )}

      <form onSubmit={handleSave} className="bg-white rounded-xl border border-slate-200 p-6 space-y-6">
        <fieldset disabled={readOnly} className="min-w-0 space-y-6 border-0 p-0">
        <div className="space-y-4">
          <label className="block text-sm font-medium text-slate-700">
            Active platform payment provider
            <select
              value={form.provider}
              onChange={event => {
                const provider = event.target.value as 'eganow' | 'hubtel' | 'paystack';
                setForm(current => ({
                  ...current,
                  provider,
                  apiBaseUrl: '',
                  apiUsername: '',
                  apiPassword: '',
                  merchantCode: '',
                  webhookUrl: '',
                  payoutXAuth: '',
                }));
              }}
              className="mt-1 w-full px-3 py-2 border border-slate-200 rounded-lg text-sm"
            >
              <option value="eganow">Eganow</option>
              <option value="hubtel">Hubtel</option>
              <option value="paystack">Paystack</option>
            </select>
          </label>
          <h4 className="text-sm font-semibold text-slate-800">Platform {form.provider} credentials</h4>
          {isEganow && <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Production API Base URL
            <input type="url" value={form.apiBaseUrl} onChange={e => setForm(f => ({ ...f, apiBaseUrl: e.target.value }))} className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500" placeholder="https://your-production-eganow-host" /></label>
            <p className="text-xs text-slate-400 mt-1">Use the production host from your Eganow merchant documentation. Sandbox hosts are rejected.</p>
          </div>}
          {form.provider !== 'paystack' && <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">{isHubtel ? 'Hubtel API ID' : 'Eganow API Username'}
            <input type="text" value={form.apiUsername} onChange={e => setForm(f => ({ ...f, apiUsername: e.target.value }))} className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500" placeholder={isHubtel ? 'Hubtel API ID' : 'Eganow API username'} /></label>
          </div>}
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">{form.provider === 'paystack' ? 'Paystack Secret Key' : isHubtel ? 'Hubtel API Key' : 'Eganow API Password'}
            <input type="password" value={form.apiPassword} onChange={e => setForm(f => ({ ...f, apiPassword: e.target.value }))} className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500" placeholder={selectedProviderConfigured && config?.hasApiPassword ? 'Leave blank to keep current' : `Enter ${form.provider} secret`} autoComplete="new-password" /></label>
          </div>
          {form.provider !== 'paystack' && <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">{isHubtel ? 'Hubtel collection account number' : 'Eganow x-Auth'}
            <input type="text" value={form.merchantCode} onChange={e => setForm(f => ({ ...f, merchantCode: e.target.value }))} className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500" placeholder={isHubtel ? 'Collection account number' : 'Eganow x-Auth value'} autoComplete="off" /></label>
          </div>}
          <div>
            <label className="block text-sm font-medium text-slate-700 mb-1">Webhook URL
            <input type="url" value={form.webhookUrl} onChange={e => setForm(f => ({ ...f, webhookUrl: e.target.value }))} className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 focus:border-indigo-500" placeholder={`https://your-domain.com/api/v1/platform-admin/subscriptions/webhook/${form.provider}`} /></label>
            <p className="text-xs text-slate-400 mt-1">Register this provider-specific URL for both collection and payout events.</p>
          </div>
          {isHubtel && <label className="block text-sm font-medium text-slate-700">
            Hubtel disbursement account number
            <input value={form.payoutXAuth} onChange={e => setForm(f => ({ ...f, payoutXAuth: e.target.value }))} autoComplete="off" className="mt-1 w-full px-3 py-2 border border-slate-200 rounded-lg text-sm" placeholder={config?.hasPayoutXAuth && selectedProviderConfigured ? 'Leave blank to keep current' : 'Disbursement account number'} />
          </label>}
        </div>

        <div className="border-t border-slate-200 pt-6 space-y-4">
          <h4 className="text-sm font-semibold text-slate-800">Entitlement & Billing Policy</h4>
          <label className="flex items-start gap-3 p-3 border border-slate-200 rounded-lg">
            <input type="checkbox" checked={form.strictModuleEntitlementEnforcement} onChange={e => setForm(f => ({ ...f, strictModuleEntitlementEnforcement: e.target.checked }))} className="mt-1" />
            <div>
              <div className="text-sm font-medium text-slate-800">Strict module entitlement enforcement</div>
              <div className="text-xs text-slate-500">When enabled, tenants with no explicit plan module mappings are not legacy-allowed-all. Use after plan mappings are fully configured.</div>
            </div>
          </label>
          <label className="flex items-start gap-3 p-3 border border-slate-200 rounded-lg">
            <input type="checkbox" checked={form.publicStorefrontBypass} onChange={e => setForm(f => ({ ...f, publicStorefrontBypass: e.target.checked }))} className="mt-1" />
            <div>
              <div className="text-sm font-medium text-slate-800">Public storefront bypass</div>
              <div className="text-xs text-slate-500">Keep anonymous/public storefront access paths bypassed by module entitlement checks. Disable only if you intentionally want public storefront routes gated by entitlements.</div>
            </div>
          </label>
          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            <div>
              <label className="block text-sm font-medium text-slate-700 mb-1">Entitlement UI mode
              <select value={form.entitlementUiMode} onChange={e => setForm(f => ({ ...f, entitlementUiMode: e.target.value as 'hide' | 'lock' }))} className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm">
                <option value="hide">Hide locked modules</option>
                <option value="lock">Show locked modules with lock/CTA</option>
              </select></label>
              <p className="text-xs text-slate-400 mt-1">Controls tenant navigation behavior. API enforcement always applies.</p>
            </div>
            <div>
              <label className="block text-sm font-medium text-slate-700 mb-1">Usage billing mode
              <select value={form.usageBillingMode} onChange={e => setForm(f => ({ ...f, usageBillingMode: e.target.value as 'tracked_only' | 'bill_overage' }))} className="w-full px-3 py-2 border border-slate-200 rounded-lg text-sm">
                <option value="tracked_only">Tracked only (not auto-charged)</option>
                <option value="bill_overage">Bill overage (reserved, currently tracked only)</option>
              </select></label>
              <p className="text-xs text-slate-400 mt-1">Overage charging is reserved; current runtime keeps usage non-billable.</p>
            </div>
          </div>
        </div>

        <button type="submit" disabled={saving || readOnly} className="px-4 py-2 bg-indigo-600 text-white text-sm font-medium rounded-lg hover:bg-indigo-700 disabled:opacity-50">
          {saving ? 'Saving...' : `Save ${form.provider} payment configuration`}
        </button>
        </fieldset>
      </form>

      <div className="p-4 bg-amber-50 border border-amber-200 rounded-lg">
        <div className="flex items-start gap-2">
          <AlertCircle size={16} className="text-amber-600 mt-0.5" />
          <div className="text-xs text-amber-700">
            <strong>Security Note:</strong> Credentials are used to charge tenant subscriptions. Entitlement policy changes affect tenant access behavior; strict enforcement can block legacy tenants without explicit plan mappings.
          </div>
        </div>
      </div>
    </div>
  );
}

interface PlatformSettlementBalances {
  collectionAccountId: string | null;
  collectionBalance: number;
  collectionAvailableBalance: number | null;
  collectionCurrency: string;
  payoutAccountId: string | null;
  payoutBalance: number;
  payoutAvailableBalance: number | null;
  payoutCurrency: string;
}

interface PlatformSettlementPayout {
  id: string;
  sourceInvoiceId: string | null;
  transactionId: string;
  provider: string;
  providerReference: string | null;
  eganowReferenceNo: string | null;
  accountName: string;
  accountNumberMasked: string;
  amount: number;
  currency: string;
  status: string;
  failureReason: string | null;
  createdAt: string;
}

interface PlatformSettlementTransfer {
  id: string;
  amount: number;
  currency: string;
  providerReference: string | null;
  status: string;
  failureReason: string | null;
  createdAt: string;
}

export function PlatformAdminTransactionsPage() {
  return <PlatformSettlementPanel />;
}

function PlatformSettlementPanel({
  active = true,
  invoices: providedInvoices,
  billingConfig: providedBillingConfig,
  onInvoicesUpdated,
}: {
  active?: boolean;
  invoices?: SubscriptionInvoice[];
  billingConfig?: PlatformBillingConfig | null;
  onInvoicesUpdated?: () => Promise<void>;
} = {}) {
  const [localConfig, setLocalConfig] = useState<PlatformBillingConfig | null>(null);
  const config = providedBillingConfig === undefined ? localConfig : providedBillingConfig;
  const [balances, setBalances] = useState<PlatformSettlementBalances | null>(null);
  const [payouts, setPayouts] = useState<PlatformSettlementPayout[]>([]);
  const [transfers, setTransfers] = useState<PlatformSettlementTransfer[]>([]);
  const [localInvoices, setLocalInvoices] = useState<SubscriptionInvoice[]>([]);
  const invoices = providedInvoices ?? localInvoices;
  const [transferAmount, setTransferAmount] = useState('');
  const [payoutAmount, setPayoutAmount] = useState('');
  const [narration, setNarration] = useState('');
  const [sourceInvoiceId, setSourceInvoiceId] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');
  const [loading, setLoading] = useState(true);
  const mounted = useRef(false);
  const refreshVersion = useRef(0);
  const activeRef = useRef(active);
  activeRef.current = active;

  const getJson = async <T,>(path: string): Promise<T> => {
    const response = await api.fetchRaw(`${API_BASE}${path}`);
    const data = await response.json().catch(() => ({}));
    if (!response.ok) throw new Error(data.error || data.message || `Request failed (${response.status})`);
    return data as T;
  };

  const postJson = async <T,>(path: string): Promise<T> => {
    const response = await api.fetchRaw(`${API_BASE}${path}`, {
      method: 'POST',
    });
    const data = await response.json().catch(() => ({}));
    if (!response.ok) throw new Error(data.error || data.message || `Request failed (${response.status})`);
    return data as T;
  };

  const refresh = async () => {
    if (!mounted.current || !activeRef.current) return;
    const version = ++refreshVersion.current;
    const isCurrent = () => mounted.current && activeRef.current && refreshVersion.current === version;
    setError('');
    setLoading(true);
    const results = await Promise.allSettled([
      providedBillingConfig === undefined
        ? getJson<PlatformBillingConfig>('/platform-admin/subscriptions/billing-config')
        : Promise.resolve(providedBillingConfig),
      getJson<PlatformSettlementBalances>('/platform-admin/subscriptions/billing-config/settlement-balances'),
      getJson<PlatformSettlementPayout[]>('/platform-admin/subscriptions/billing-config/payouts?limit=50'),
      getJson<PlatformSettlementTransfer[]>('/platform-admin/subscriptions/billing-config/transfers?limit=50'),
    ]);
    if (!isCurrent()) return;

    const failures: string[] = [];
    if (providedBillingConfig === undefined) {
      if (results[0]?.status === 'fulfilled') setLocalConfig(results[0].value);
      else failures.push(results[0]?.reason instanceof Error ? results[0].reason.message : 'Could not load billing configuration.');
    }
    if (results[1]?.status === 'fulfilled') setBalances(results[1].value);
    else failures.push(results[1]?.reason instanceof Error ? results[1].reason.message : 'Could not load settlement balances.');
    if (results[2]?.status === 'fulfilled') setPayouts(results[2].value);
    else failures.push(results[2]?.reason instanceof Error ? results[2].reason.message : 'Could not load platform payouts.');
    if (results[3]?.status === 'fulfilled') setTransfers(results[3].value);
    else failures.push(results[3]?.reason instanceof Error ? results[3].reason.message : 'Could not load platform transfers.');

    let nextLocalInvoices: SubscriptionInvoice[] | undefined;
    if (providedInvoices === undefined) {
      const [invoiceResult] = await Promise.allSettled([
        getJson<SubscriptionInvoice[]>('/platform-admin/subscriptions/invoices'),
      ]);
      if (invoiceResult?.status === 'fulfilled') {
        nextLocalInvoices = invoiceResult.value;
      } else {
        failures.push(invoiceResult?.reason instanceof Error ? invoiceResult.reason.message : 'Could not load subscription invoices.');
      }
    }

    if (!isCurrent()) return;
    if (nextLocalInvoices) {
      setLocalInvoices(nextLocalInvoices);
      setSourceInvoiceId(current => current || nextLocalInvoices.find(invoice => invoice.status === 'paid')?.id || '');
    }
    setError(failures.join('\n'));
    setLoading(false);
  };

  useEffect(() => {
    mounted.current = true;
    return () => { mounted.current = false; };
  }, []);

  useEffect(() => {
    void refresh();
  }, []);

  useEffect(() => {
    if (!active) return;
    const timer = window.setInterval(() => { void refresh(); }, 25_000);
    return () => {
      window.clearInterval(timer);
      refreshVersion.current += 1;
    };
  }, [active]);

  useEffect(() => {
    if (!active) {
      refreshVersion.current += 1;
      setLoading(false);
    }
  }, [active]);

  useEffect(() => {
    if (providedInvoices === undefined) return;
    setSourceInvoiceId(current => current || providedInvoices.find(invoice => invoice.status === 'paid')?.id || '');
  }, [providedInvoices]);

  const transfer = async (event: React.FormEvent) => {
    event.preventDefault();
    const amount = Number(transferAmount);
    if (!Number.isFinite(amount) || amount <= 0) return setError('Enter an amount greater than zero.');
    if (!await confirmAction(`Transfer ${amount.toFixed(2)} ${balances?.collectionCurrency ?? ''} from platform Collection to Payout? This is a real provider transfer.`)) return;
    if (!mounted.current) return;
    setBusy(true);
    setError('');
    setMessage('');
    try {
      const response = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/billing-config/transfer`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ amount }),
      });
      const result = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(result.error || 'Could not transfer platform funds.');
      if (!mounted.current) return;
      setMessage(`Platform Collection → Payout transfer ${result.status}.`);
      setTransferAmount('');
      await refresh();
    } catch (err) {
      if (mounted.current) setError(err instanceof Error ? err.message : 'Could not transfer platform funds.');
    } finally {
      if (mounted.current) setBusy(false);
    }
  };

  const payout = async (event: React.FormEvent) => {
    event.preventDefault();
    const amount = Number(payoutAmount);
    if (!Number.isFinite(amount) || amount <= 0) return setError('Enter an amount greater than zero.');
    const invoice = invoices.find(item => item.id === sourceInvoiceId && item.status === 'paid');
    if (!invoice) return setError('Select a paid subscription invoice as the payout source.');
    const reservedAmount = payouts
      .filter(item => item.sourceInvoiceId === invoice.id && (item.status === 'pending' || item.status === 'successful'))
      .reduce((sum, item) => sum + item.amount, 0);
    const remainingAmount = Math.max(0, invoice.amount - reservedAmount);
    if (amount > remainingAmount) return setError(`Payout amount cannot exceed the invoice's remaining ${remainingAmount.toFixed(2)} ${invoice.currency}.`);
    if (!await confirmAction(`Pay ${amount.toFixed(2)} ${invoice.currency} from ${invoice.planKey} (${invoice.purpose}) to the saved platform beneficiary? This submits a real bank/MoMo payout.`)) return;
    if (!mounted.current) return;
    setBusy(true);
    setError('');
    setMessage('');
    try {
      const response = await api.fetchRaw(`${API_BASE}/platform-admin/subscriptions/billing-config/payouts`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ idempotencyKey: crypto.randomUUID(), amount, narration: narration.trim() || null, sourceInvoiceId: invoice.id }),
      });
      const result = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(result.error || 'Could not initiate platform payout.');
      if (!mounted.current) return;
      setMessage(`Platform payout ${result.status}.`);
      setPayoutAmount('');
      setNarration('');
      setSourceInvoiceId('');
      await refresh();
    } catch (err) {
      if (mounted.current) setError(err instanceof Error ? err.message : 'Could not initiate platform payout.');
    } finally {
      if (mounted.current) setBusy(false);
    }
  };

  const eligibleInvoices = invoices.filter(invoice => {
    if (invoice.status !== 'paid' || invoice.amount <= 0) return false;
    const reserved = payouts
      .filter(item => item.sourceInvoiceId === invoice.id && (item.status === 'pending' || item.status === 'successful'))
      .reduce((sum, item) => sum + item.amount, 0);
    return invoice.amount - reserved > 0;
  });
  const selectedInvoice = eligibleInvoices.find(invoice => invoice.id === sourceInvoiceId);
  const selectedInvoiceReservedAmount = selectedInvoice
    ? payouts.filter(item => item.sourceInvoiceId === selectedInvoice.id && (item.status === 'pending' || item.status === 'successful'))
      .reduce((sum, item) => sum + item.amount, 0)
    : 0;
  const selectedInvoiceRemainingAmount = selectedInvoice
    ? Math.max(0, selectedInvoice.amount - selectedInvoiceReservedAmount)
    : 0;
  const supportsInternalTransfers = config?.provider.toLowerCase() !== 'paystack';

  const refreshPayout = async (payoutItem: PlatformSettlementPayout) => {
    setBusy(true);
    setError('');
    try {
      await postJson(`/platform-admin/subscriptions/billing-config/payouts/${payoutItem.id}/refresh`);
      if (!mounted.current) return;
      setMessage('Platform payout status refreshed.');
      await refresh();
    } catch (err) {
      if (mounted.current) setError(err instanceof Error ? err.message : 'Could not refresh platform payout status.');
    } finally {
      if (mounted.current) setBusy(false);
    }
  };

  const refreshInvoice = async (invoice: SubscriptionInvoice) => {
    setBusy(true);
    setError('');
    try {
      const result = await postJson<{ status: string }>(`/platform-admin/subscriptions/invoices/${invoice.id}/refresh`);
      if (!mounted.current) return;
      setMessage(`Subscription collection status: ${result.status}.`);
      await onInvoicesUpdated?.();
      await refresh();
    } catch (err) {
      if (mounted.current) setError(err instanceof Error ? err.message : 'Could not refresh subscription collection status.');
    } finally {
      if (mounted.current) setBusy(false);
    }
  };

  return (
    <section className="space-y-4">
      <div className="flex items-center justify-between gap-3">
        <div><h3 className="font-semibold text-slate-800">Platform transactions</h3><p className="text-xs text-slate-500">These balances belong to the platform billing provider. Subscription payments are collected through this provider and their status is verified by callbacks and status checks. Platform GL mapping is not enabled.</p></div>
        <button type="button" className="rounded-lg border border-slate-300 px-3 py-2 text-sm" disabled={busy || loading} onClick={() => void refresh()}>{loading ? 'Refreshing…' : 'Refresh balances'}</button>
      </div>
      {error && <div role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700"><p className="whitespace-pre-wrap">{error}</p><button type="button" className="mt-2 font-medium underline" disabled={loading} onClick={() => void refresh()}>Retry</button></div>}
      {message && <p role="status" className="rounded-lg bg-green-50 p-3 text-sm text-green-800">{message}</p>}
      {loading && !balances && <p role="status" className="text-sm text-slate-500">Loading platform transaction data…</p>}
      {balances && (
        <>
          <div className="grid gap-3 md:grid-cols-2">
            <PlatformBalanceCard title="Platform Collection" accountId={balances.collectionAccountId} current={balances.collectionBalance} available={balances.collectionAvailableBalance} currency={balances.collectionCurrency} />
            <PlatformBalanceCard title="Platform Payout" accountId={balances.payoutAccountId} current={balances.payoutBalance} available={balances.payoutAvailableBalance} currency={balances.payoutCurrency} />
          </div>
          {supportsInternalTransfers && <form onSubmit={transfer} className="grid gap-3 rounded-lg border p-4 md:grid-cols-2 md:items-end">
            <p className="text-sm text-slate-600">Move accumulated funds from this provider's Collection account to its Payout account.</p>
            <div className="flex gap-2"><input type="number" min="0.01" max={balances.collectionAvailableBalance ?? balances.collectionBalance} step="0.01" required aria-label="Transfer amount" className="w-full rounded-lg border px-3 py-2" value={transferAmount} onChange={event => setTransferAmount(event.target.value)} /><button className="rounded-lg bg-indigo-600 px-4 py-2 text-white disabled:opacity-50" disabled={busy || !transferAmount || Number(transferAmount) > (balances.collectionAvailableBalance ?? balances.collectionBalance)}>Transfer</button></div>
          </form>}
          <form onSubmit={payout} className="grid gap-3 rounded-lg border p-4 md:grid-cols-4 md:items-end">
            <label className="text-sm font-medium">Paid invoice source<select required className="mt-1 w-full rounded-lg border px-3 py-2" value={sourceInvoiceId} onChange={event => setSourceInvoiceId(event.target.value)}><option value="">Select a paid invoice</option>{eligibleInvoices.map(invoice => <option key={invoice.id} value={invoice.id}>{invoice.planKey} · {invoice.purpose} · {invoice.currency} {invoice.amount.toFixed(2)}</option>)}</select></label>
            <label className="text-sm font-medium">Payout amount<input type="number" min="0.01" max={selectedInvoiceRemainingAmount || undefined} step="0.01" required className="mt-1 w-full rounded-lg border px-3 py-2" value={payoutAmount} onChange={event => setPayoutAmount(event.target.value)} /><span className="mt-1 block text-xs text-slate-500">Remaining eligible: {selectedInvoice?.currency ?? ''} {selectedInvoiceRemainingAmount.toFixed(2)}</span></label>
            <label className="text-sm font-medium">Narration (optional)<input maxLength={160} className="mt-1 w-full rounded-lg border px-3 py-2" value={narration} onChange={event => setNarration(event.target.value)} /></label>
            <button className="rounded-lg bg-indigo-600 px-4 py-2 text-white disabled:opacity-50" disabled={busy || !payoutAmount || !selectedInvoice || Number(payoutAmount) > (balances.payoutAvailableBalance ?? balances.payoutBalance) || Number(payoutAmount) > selectedInvoiceRemainingAmount}>Pay out to saved beneficiary</button>
          </form>
        </>
      )}
      <div className="overflow-x-auto rounded-lg border">
        <h4 className="border-b px-4 py-3 text-sm font-semibold">Platform-provider subscription collections</h4>
        <table className="min-w-full text-left text-sm"><thead className="bg-slate-50 text-xs uppercase text-slate-500"><tr><th className="px-4 py-2">Transaction</th><th className="px-4 py-2">Tenant</th><th className="px-4 py-2">Amount</th><th className="px-4 py-2">Status</th><th className="px-4 py-2">Action</th></tr></thead><tbody className="divide-y">
          {invoices.filter(invoice => !invoice.gatewayConfigId).map(invoice => <tr key={invoice.id}><td className="px-4 py-2 font-mono text-xs">{invoice.paymentReference || invoice.id}</td><td className="px-4 py-2">{invoice.tenantId}</td><td className="px-4 py-2">{new Intl.NumberFormat(undefined, { style: 'currency', currency: invoice.currency }).format(invoice.amount)}</td><td className="px-4 py-2">{invoice.status}{invoice.failureReason ? `: ${invoice.failureReason}` : ''}</td><td className="px-4 py-2">{(invoice.status === 'pending' || invoice.failureReason === 'Transaction remained pending for 30 minutes and was marked failed locally; verify receipt before recording manually.' || invoice.failureReason === 'Transaction timed out after 10 minutes; manual status reconciliation is available.') && <button type="button" disabled={busy} className="text-indigo-700 hover:underline" onClick={() => void refreshInvoice(invoice)}>Check status</button>}</td></tr>)}
          {!invoices.some(invoice => !invoice.gatewayConfigId) && <tr><td className="px-4 py-3 text-slate-500" colSpan={5}>No platform-provider subscription collections recorded.</td></tr>}
        </tbody></table>
      </div>
      <div className="overflow-x-auto rounded-lg border">
        <h4 className="border-b px-4 py-3 text-sm font-semibold">Platform external payouts</h4>
        <table className="min-w-full text-left text-sm"><thead className="bg-slate-50 text-xs uppercase text-slate-500"><tr><th className="px-4 py-2">Provider</th><th className="px-4 py-2">Amount</th><th className="px-4 py-2">Source invoice</th><th className="px-4 py-2">Beneficiary</th><th className="px-4 py-2">Status</th><th className="px-4 py-2">Action</th></tr></thead><tbody className="divide-y">
          {payouts.map(item => <tr key={item.id}><td className="px-4 py-2 capitalize">{item.provider}</td><td className="px-4 py-2">{new Intl.NumberFormat(undefined, { style: 'currency', currency: item.currency }).format(item.amount)}</td><td className="px-4 py-2 font-mono text-xs">{item.sourceInvoiceId || '—'}</td><td className="px-4 py-2">{item.accountName} · {item.accountNumberMasked}</td><td className="px-4 py-2">{item.status}{item.failureReason ? `: ${item.failureReason}` : ''}</td><td className="px-4 py-3">{(item.status === 'pending' || item.failureReason === 'Eganow returned an unrecognized payout status.' || item.failureReason === 'Transaction remained pending for 30 minutes and was marked failed locally; verify receipt before recording manually.' || item.failureReason === 'Transaction timed out after 10 minutes; manual status reconciliation is available.') && <button type="button" disabled={busy} className="text-indigo-700 hover:underline" onClick={() => void refreshPayout(item)}>Check status</button>}</td></tr>)}
          {!payouts.length && <tr><td className="px-4 py-3 text-slate-500" colSpan={6}>No platform payouts recorded.</td></tr>}
        </tbody></table>
      </div>
      <div className="overflow-x-auto rounded-lg border">
        <h4 className="border-b px-4 py-3 text-sm font-semibold">Platform Collection → Payout transfers</h4>
        <table className="min-w-full text-left text-sm"><thead className="bg-slate-50 text-xs uppercase text-slate-500"><tr><th className="px-4 py-2">Amount</th><th className="px-4 py-2">Status</th><th className="px-4 py-2">Reference</th><th className="px-4 py-2">Created</th></tr></thead><tbody className="divide-y">
          {transfers.map(item => <tr key={item.id}><td className="px-4 py-2">{new Intl.NumberFormat(undefined, { style: 'currency', currency: item.currency }).format(item.amount)}</td><td className="px-4 py-2">{item.status}{item.failureReason ? `: ${item.failureReason}` : ''}</td><td className="px-4 py-2 font-mono text-xs">{item.providerReference || '—'}</td><td className="px-4 py-2">{new Date(item.createdAt).toLocaleString()}</td></tr>)}
          {!transfers.length && <tr><td className="px-4 py-3 text-slate-500" colSpan={4}>No platform transfers recorded.</td></tr>}
        </tbody></table>
      </div>
    </section>
  );
}

function PlatformBalanceCard({
  title,
  accountId,
  current,
  available,
  currency,
}: {
  title: string;
  accountId: string | null;
  current: number;
  available: number | null;
  currency: string;
}) {
  const format = (amount: number) => new Intl.NumberFormat(undefined, { style: 'currency', currency }).format(amount);
  return (
    <div className="rounded-lg border p-4">
      <p className="text-xs text-slate-500">{title} · {accountId || 'account id unavailable'}</p>
      <div className="mt-3 grid grid-cols-2 gap-3">
        <div><p className="text-xs text-slate-500">Current</p><p className="text-lg font-semibold">{format(current)}</p></div>
        <div><p className="text-xs text-slate-500">Available</p><p className="text-lg font-semibold">{available === null ? 'Not provided' : format(available)}</p></div>
      </div>
    </div>
  );
}
