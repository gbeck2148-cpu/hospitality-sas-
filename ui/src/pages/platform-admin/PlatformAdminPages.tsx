import { confirmAction, Modal as SharedModal, showError } from '../../components/shared';
import { useState, useEffect, useCallback, useRef, useId, type FormEvent } from 'react';
import { Link, useLocation, useNavigate } from 'react-router-dom';
import { api } from '../../lib/api';
import type { PlatformAnalyticsOverview, TenantSummary, TenantDetail, TenantUsage, FeatureFlag, IntegrationConfig, PlatformAdminRole } from '../../lib/platformAdminTypes';
import { usePlatformAdminAuth } from '../../hooks/usePlatformAdminAuth';
import { Building2, Plus, Eye, AlertCircle, Activity, Shield, ArrowRight, RefreshCw } from 'lucide-react';
import { Bar, BarChart, CartesianGrid, Legend, Line, LineChart, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { PlatformStorefrontChannelsPanel } from './PlatformStorefrontChannelsPanel';
import '../dashboard/overview.css';

function getUtcRange(days: number) {
  const to = new Date();
  const from = new Date(to);
  from.setUTCDate(from.getUTCDate() - (days - 1));
  return { from: from.toISOString().slice(0, 10), to: to.toISOString().slice(0, 10) };
}

export function PlatformAdminDashboardPage() {
  const [tenants, setTenants] = useState<TenantSummary[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [analytics, setAnalytics] = useState<PlatformAnalyticsOverview | null>(null);
  const [analyticsLoading, setAnalyticsLoading] = useState(true);
  const [analyticsError, setAnalyticsError] = useState<string | null>(null);
  const [rangeDays, setRangeDays] = useState(30);
  const [currency, setCurrency] = useState('');
  const dates = getUtcRange(rangeDays);

  const loadTenants = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      setTenants(await api.get<TenantSummary[]>('/platform-admin/tenants'));
    } catch (loadError) {
      setError(loadError instanceof Error ? loadError.message : 'Could not load tenant directory.');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => { void loadTenants(); }, [loadTenants]);

  const loadAnalytics = useCallback(async () => {
    setAnalyticsLoading(true);
    setAnalyticsError(null);
    try {
      setAnalytics(await api.get<PlatformAnalyticsOverview>('/platform-admin/tenants/analytics', dates));
    } catch (loadError) {
      setAnalytics(null);
      setAnalyticsError(loadError instanceof Error ? loadError.message : 'Could not load platform analytics.');
    } finally {
      setAnalyticsLoading(false);
    }
  }, [dates.from, dates.to]);

  useEffect(() => { void loadAnalytics(); }, [loadAnalytics]);

  const currencies = [...new Set((analytics?.subscriptionSales ?? []).map(point => point.currencyCode))].sort();
  const selectedCurrency = currencies.includes(currency) ? currency : (currencies[0] ?? '');
  const currencySales = (analytics?.subscriptionSales ?? []).filter(point => point.currencyCode === selectedCurrency);
  const paidSalesByDate = new Map(currencySales.map(point => [point.date, point]));
  const subscriptionSalesChart = (analytics?.growth ?? []).map(point => ({
    date: point.date,
    paidAmount: paidSalesByDate.get(point.date)?.paidAmount ?? 0,
    invoiceCount: paidSalesByDate.get(point.date)?.invoiceCount ?? 0,
  }));
  const activeTenants = tenants.filter(t => t.status === 'active').length;
  const statusCounts = [
    { key: 'active', label: 'Active', count: activeTenants },
    { key: 'maintenance', label: 'Maintenance', count: tenants.filter(t => t.status === 'maintenance').length },
    { key: 'suspended', label: 'Suspended', count: tenants.filter(t => t.status === 'suspended').length },
    { key: 'offboarded', label: 'Offboarded', count: tenants.filter(t => t.status === 'offboarded').length },
    { key: 'other', label: 'Other status', count: tenants.filter(t => !['active', 'maintenance', 'suspended', 'offboarded'].includes(t.status)).length },
  ];

  if (loading) {
    return <div className="platform-overview__state" role="status"><span className="platform-overview__spinner" />Loading tenant portfolio…</div>;
  }

  return (
    <div className="platform-overview">
      <header className="platform-overview__header">
        <div>
          <h2>Platform health</h2>
          <p>Tenant growth, active login accounts, enabled features, and platform subscription sales.</p>
        </div>
        <div className="platform-overview__actions">
          <label className="platform-overview__range">
            <span>Analytics period</span>
            <select aria-label="Platform analytics period" value={rangeDays} onChange={event => setRangeDays(Number(event.target.value))}>
              <option value={30}>30 days</option>
              <option value={90}>90 days</option>
              <option value={365}>365 days</option>
            </select>
          </label>
          <a href="/admin/tenants" className="platform-overview__button">View tenant directory <ArrowRight size={15} aria-hidden="true" /></a>
          <Link to="/admin/tenants" state={{ openOnboard: true }} className="platform-overview__button platform-overview__button--primary"><Plus size={15} aria-hidden="true" /> Onboard tenant</Link>
        </div>
      </header>

      {error ? (
        <section className="platform-overview__error" role="alert">
          <AlertCircle size={20} aria-hidden="true" />
          <div><strong>Tenant portfolio unavailable</strong><p>{error}</p></div>
          <button type="button" onClick={() => void loadTenants()}><RefreshCw size={15} aria-hidden="true" /> Retry</button>
        </section>
      ) : (
        <>
          <section className="platform-overview__portfolio" aria-label="Platform portfolio summary">
            <div className="platform-overview__portfolio-heading">
              <div>
                <h3>Tenant portfolio</h3>
                <p>Directory snapshot · status and account scale</p>
              </div>
              <Building2 size={22} aria-hidden="true" />
            </div>
            <div className="platform-overview__readouts">
              <div className="platform-overview__readout platform-overview__readout--lead">
                <span>Total tenants</span>
                <strong>{analyticsLoading ? '…' : analyticsError ? '—' : analytics?.tenantCount}</strong>
              </div>
              <div className="platform-overview__readout">
                <span>Active</span>
                <strong>{analyticsLoading ? '…' : analyticsError ? '—' : analytics?.activeTenantCount}</strong>
              </div>
              <div className="platform-overview__readout">
                <span>Venues</span>
                <strong>{analyticsLoading ? '…' : analyticsError ? '—' : analytics?.venueCount}</strong>
              </div>
              <div className="platform-overview__readout">
                <span>Active login accounts</span>
                <strong>{analyticsLoading ? '…' : analyticsError ? '—' : analytics?.activeLoginAccountCount}</strong>
                <small>Tenant accounts marked active</small>
              </div>
            </div>
          </section>

          {analyticsError && (
            <section className="platform-overview__error" role="alert">
              <AlertCircle size={20} aria-hidden="true" />
              <div><strong>Platform analytics unavailable</strong><p>{analyticsError}</p></div>
              <button type="button" onClick={() => void loadAnalytics()}><RefreshCw size={15} aria-hidden="true" /> Retry</button>
            </section>
          )}

          <div className="platform-overview__analytics">
            <section className="platform-overview__chart">
              <div className="platform-overview__section-heading">
                <div><h3>Platform growth</h3><p>New tenants, venues, and active login accounts · UTC</p></div>
              </div>
              {analyticsLoading ? <div className="platform-overview__chart-state" role="status">Loading growth data…</div>
                : analyticsError ? <div className="platform-overview__chart-state">Growth data is unavailable.</div>
                  : !analytics?.growth.some(point => point.newTenants || point.newVenues || point.activeLoginAccountsCreated)
                    ? <div className="platform-overview__chart-state">No new tenant, venue, or active account records in this period.</div>
                    : <div className="platform-overview__chart-body">
                      <ResponsiveContainer width="100%" height={280}>
                        <LineChart data={analytics?.growth ?? []} margin={{ top: 12, right: 12, left: 0, bottom: 4 }}>
                          <CartesianGrid vertical={false} stroke="var(--chart-grid)" />
                          <XAxis dataKey="date" stroke="var(--chart-axis)" tick={{ fill: 'var(--chart-axis)' }} minTickGap={24} tickFormatter={value => String(value).slice(5)} />
                          <YAxis allowDecimals={false} stroke="var(--chart-axis)" tick={{ fill: 'var(--chart-axis)' }} width={36} />
                          <Tooltip labelFormatter={value => `UTC ${value}`} />
                          <Legend />
                          <Line type="monotone" dataKey="newTenants" name="Tenants" stroke="var(--chart-blue)" strokeWidth={2} dot={false} />
                          <Line type="monotone" dataKey="newVenues" name="Venues" stroke="var(--chart-green)" strokeWidth={2} dot={false} />
                          <Line type="monotone" dataKey="activeLoginAccountsCreated" name="Active login accounts" stroke="#cf9140" strokeWidth={2} dot={false} />
                        </LineChart>
                      </ResponsiveContainer>
                    </div>}
            </section>

            <section className="platform-overview__chart">
              <div className="platform-overview__section-heading">
                <div><h3>Feature enablement</h3><p>Enabled flags across active tenants</p></div>
              </div>
              {analyticsLoading ? <div className="platform-overview__chart-state" role="status">Loading feature data…</div>
                : analyticsError ? <div className="platform-overview__chart-state">Feature data is unavailable.</div>
                  : !analytics?.featureAdoption.length
                    ? <div className="platform-overview__chart-state">No enabled feature flags are recorded for active tenants.</div>
                    : <div className="platform-overview__chart-body">
                      <ResponsiveContainer width="100%" height={280}>
                        <BarChart data={analytics.featureAdoption.slice(0, 10)} margin={{ top: 12, right: 12, left: 0, bottom: 36 }}>
                          <CartesianGrid vertical={false} stroke="var(--chart-grid)" />
                          <XAxis dataKey="featureKey" stroke="var(--chart-axis)" tick={{ fill: 'var(--chart-axis)' }} interval={0} angle={-24} textAnchor="end" height={58} tickFormatter={value => String(value).replace(/_/g, ' ')} />
                          <YAxis allowDecimals={false} stroke="var(--chart-axis)" tick={{ fill: 'var(--chart-axis)' }} width={36} />
                          <Tooltip formatter={value => [value ?? 0, 'Active tenants']} />
                          <Bar dataKey="enabledTenantCount" name="Enabled tenants" fill="var(--chart-green)" radius={[4, 4, 0, 0]} />
                        </BarChart>
                      </ResponsiveContainer>
                    </div>}
            </section>

            <section className="platform-overview__chart platform-overview__chart--wide">
              <div className="platform-overview__section-heading">
                <div><h3>Platform subscription sales</h3><p>Paid platform invoices only · no tenant order revenue · {dates.from} to {dates.to} UTC</p></div>
                <label className="platform-overview__currency">
                  <span>Invoice currency</span>
                  <select aria-label="Subscription sales currency" value={selectedCurrency} onChange={event => setCurrency(event.target.value)} disabled={!currencies.length}>
                    {currencies.map(code => <option key={code} value={code}>{code}</option>)}
                    {!currencies.length && <option value="">No paid invoices</option>}
                  </select>
                </label>
              </div>
              {analyticsLoading ? <div className="platform-overview__chart-state" role="status">Loading subscription sales…</div>
                : analyticsError ? <div className="platform-overview__chart-state">Subscription sales are unavailable.</div>
                  : !currencySales.length
                    ? <div className="platform-overview__chart-state">No paid subscription invoices in this period.</div>
                    : <div className="platform-overview__chart-body">
                      <ResponsiveContainer width="100%" height={280}>
                        <LineChart data={subscriptionSalesChart} margin={{ top: 12, right: 12, left: 12, bottom: 4 }}>
                          <CartesianGrid vertical={false} stroke="var(--chart-grid)" />
                          <XAxis dataKey="date" stroke="var(--chart-axis)" tick={{ fill: 'var(--chart-axis)' }} minTickGap={24} tickFormatter={value => String(value).slice(5)} />
                          <YAxis stroke="var(--chart-axis)" tick={{ fill: 'var(--chart-axis)' }} tickFormatter={value => Number(value).toLocaleString()} />
                          <Tooltip
                            labelFormatter={value => `UTC ${value}`}
                            formatter={(value, name) => [String(name).toLowerCase().includes('sales') ? `${Number(value).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })} ${selectedCurrency}` : value ?? 0, String(name).toLowerCase().includes('sales') ? 'Paid sales' : 'Invoices']}
                          />
                          <Line type="monotone" dataKey="paidAmount" name="Paid sales" stroke="var(--chart-blue)" strokeWidth={2.5} dot={false} />
                        </LineChart>
                      </ResponsiveContainer>
                    </div>}
            </section>
          </div>

          <section className="platform-overview__status" aria-label="Tenant status distribution">
            <div className="platform-overview__section-heading">
              <div><h3>Tenant status</h3><p>Current status from the tenant directory</p></div>
              <span>{tenants.length} total</span>
            </div>
            {tenants.length > 0 ? (
              <>
                <div className="platform-overview__status-bar" role="img" aria-label={statusCounts.map(item => `${item.count} ${item.label.toLowerCase()}`).join(', ')}>
                  {statusCounts.filter(item => item.count > 0).map(item => (
                    <span key={item.key} className={`platform-overview__status-segment platform-overview__status-segment--${item.key}`} style={{ width: `${(item.count / tenants.length) * 100}%` }} />
                  ))}
                </div>
                <div className="platform-overview__status-legend">
                  {statusCounts.map(item => (
                    <div key={item.key}><span className={`platform-overview__status-dot platform-overview__status-dot--${item.key}`} />{item.label}<strong>{item.count}</strong></div>
                  ))}
                </div>
              </>
            ) : (
              <div className="platform-overview__empty">No tenant statuses to report yet.</div>
            )}
          </section>

          <section className="platform-overview__directory">
            <div className="platform-overview__section-heading">
              <div><h3>Recent tenants</h3><p>Newest organizations in the directory</p></div>
              <a href="/admin/tenants" className="platform-overview__text-link">View all <ArrowRight size={15} aria-hidden="true" /></a>
            </div>
            {tenants.length === 0 ? (
              <div className="platform-overview__empty platform-overview__empty--directory">
                <Building2 size={21} aria-hidden="true" />
                <strong>No tenants yet</strong>
                <span>Onboard the first tenant to start building the platform portfolio.</span>
              </div>
            ) : (
              <div className="platform-overview__table-scroll">
                <table className="platform-overview__table">
                  <thead><tr><th>Organization</th><th>Plan</th><th>Status</th><th>Venues</th><th>Staff profiles</th><th>Created</th></tr></thead>
                  <tbody>
                    {tenants.slice(0, 8).map(tenant => (
                      <tr key={tenant.id}>
                        <td><strong>{tenant.name}</strong><span>{tenant.subdomain}</span></td>
                        <td>{tenant.planTier}</td>
                        <td><span className={`platform-overview__tenant-status platform-overview__tenant-status--${tenantStatusTone(tenant.status)}`}>{tenantStatusLabel(tenant.status)}</span></td>
                        <td>{tenant.venueCount}</td>
                        <td>{tenant.staffCount}</td>
                        <td>{new Date(tenant.createdAt).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </section>
          <p className="platform-overview__footnote">Portfolio totals are current database snapshots. Growth uses UTC creation dates; active login counts use tenant accounts marked active. Subscription sales are paid platform invoices grouped by currency, with no exchange-rate conversion.</p>
        </>
      )}
    </div>
  );
}

function tenantStatusTone(status: string) {
  switch (status) {
    case 'active': return 'active';
    case 'maintenance': return 'maintenance';
    case 'suspended': return 'suspended';
    case 'offboarded': return 'offboarded';
    default: return 'other';
  }
}

function tenantStatusLabel(status: string) {
  if (status === 'offboarded') return 'Offboarded';
  if (status === 'active') return 'Active';
  if (status === 'maintenance') return 'Maintenance';
  if (status === 'suspended') return 'Suspended';
  return status ? status.replace(/([a-z])([A-Z])/g, '$1 $2') : 'Other';
}

function statusColor(status: string) {
  switch (status) {
    case 'active': return 'bg-emerald-50 text-emerald-700';
    case 'suspended': return 'bg-red-50 text-red-700';
    case 'maintenance': return 'bg-amber-50 text-amber-700';
    case 'offboarded': return 'bg-slate-100 text-slate-500';
    default: return 'bg-slate-100 text-slate-500';
  }
}

// ============ TENANTS PAGE ============

type TenantListState =
  | { status: 'loading'; data: TenantSummary[] | null; previousError?: unknown }
  | { status: 'error'; data: TenantSummary[] | null; error: unknown }
  | { status: 'success'; data: TenantSummary[] };

export function PlatformAdminTenantsPage() {
  const location = useLocation();
  const navigate = useNavigate();
  const [tenantList, setTenantList] = useState<TenantListState>({ status: 'loading', data: null });
  const [loading, setLoading] = useState(true);
  const [showOnboard, setShowOnboard] = useState(false);
  const [pendingOnboard, setPendingOnboard] = useState(false);
  const [selectedTenant, setSelectedTenant] = useState<string | null>(null);
  const requestId = useRef(0);
  const onboardButtonRef = useRef<HTMLButtonElement>(null);
  const openOnboard = useCallback(() => setShowOnboard(true), []);

  const load = useCallback(async () => {
    const currentRequestId = ++requestId.current;
    setLoading(true);
    setTenantList(current => {
      if (current.status === 'error') {
        return { status: 'loading', data: current.data, previousError: current.error };
      }
      if (current.status === 'loading') return current;
      return { status: 'loading', data: current.data };
    });

    try {
      const data = await api.get<TenantSummary[]>('/platform-admin/tenants');
      if (currentRequestId === requestId.current) setTenantList({ status: 'success', data });
    } catch (error) {
      if (currentRequestId !== requestId.current) return;
      console.error('Could not load platform tenant list.', error);
      setTenantList(current => ({ status: 'error', data: current.data, error }));
    } finally {
      if (currentRequestId === requestId.current) setLoading(false);
    }
  }, []);

  useEffect(() => {
    void load();
    return () => { requestId.current += 1; };
  }, [load]);

  useEffect(() => {
    if (location.state?.openOnboard !== true) return;
    setPendingOnboard(true);
    navigate(`${location.pathname}${location.search}${location.hash}`, { replace: true, state: null });
  }, [location.hash, location.pathname, location.search, location.state, navigate]);

  useEffect(() => {
    if (!pendingOnboard || loading) return;
    onboardButtonRef.current?.focus();
    openOnboard();
    setPendingOnboard(false);
  }, [loading, openOnboard, pendingOnboard]);

  const hasError = tenantList.status === 'error'
    || (tenantList.status === 'loading' && 'previousError' in tenantList);
  const errorBanner = hasError && (
    <section className="platform-overview__error" role="alert">
      <AlertCircle size={20} aria-hidden="true" />
      <div>
        <strong>Tenant list unavailable</strong>
        <p>We couldn’t load the tenant list. Check your connection and try again.</p>
      </div>
      <button type="button" disabled={loading} onClick={() => void load()}>
        <RefreshCw size={15} aria-hidden="true" /> {loading ? 'Retrying…' : 'Retry'}
      </button>
    </section>
  );

  if (tenantList.status === 'loading' && tenantList.data === null && !hasError) {
    return <div className="platform-overview__state" role="status"><span className="platform-overview__spinner" />Loading tenant list…</div>;
  }

  if (tenantList.data === null) {
    return (
      <div className="space-y-5">
        {errorBanner}
        <button ref={onboardButtonRef} onClick={openOnboard} className="flex items-center gap-2 px-4 py-2.5 bg-indigo-600 text-white rounded-xl hover:bg-indigo-700 text-sm font-semibold shadow-xs shadow-indigo-200 transition">
          <Plus size={16} aria-hidden="true" /> Onboard Tenant
        </button>
        {showOnboard && <OnboardTenantModal onClose={() => setShowOnboard(false)} onDone={() => { setShowOnboard(false); load(); }} />}
      </div>
    );
  }

  const tenants = tenantList.data;

  return (
    <div className="space-y-5">
      {errorBanner}
      {loading && tenantList.status === 'loading' && (
        <div className="flex items-center gap-2 text-sm text-slate-500" role="status">
          <span className="platform-overview__spinner" />Refreshing tenant list…
        </div>
      )}
      <div className="flex items-center justify-between">
        <p className="text-sm text-slate-500">{tenants.length} tenant(s)</p>
        <button ref={onboardButtonRef} onClick={openOnboard} className="flex items-center gap-2 px-4 py-2.5 bg-indigo-600 text-white rounded-xl hover:bg-indigo-700 text-sm font-semibold shadow-xs shadow-indigo-200 transition">
          <Plus size={16} /> Onboard Tenant
        </button>
      </div>

      <div className="bg-white rounded-2xl border border-slate-200/60 shadow-xs overflow-hidden">
        <table className="w-full text-sm">
          <thead className="bg-slate-50/80 border-b border-slate-200/60">
            <tr>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Name</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Subdomain</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Plan</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Status</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Venues</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Staff</th>
              <th className="text-right px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Actions</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {tenants.map(t => (
              <tr key={t.id} className="hover:bg-slate-50/50 transition-colors">
                <td className="px-5 py-3.5 font-medium text-slate-800">{t.name}</td>
                <td className="px-5 py-3.5 text-slate-500 font-mono text-xs">{t.subdomain}</td>
                <td className="px-5 py-3.5 text-slate-500">{t.planTier}</td>
                <td className="px-5 py-3.5"><span className={`text-[11px] px-2.5 py-0.5 rounded-full font-semibold ${statusColor(t.status)}`}>{t.status}</span></td>
                <td className="px-5 py-3.5 text-slate-500">{t.venueCount}</td>
                <td className="px-5 py-3.5 text-slate-500">{t.staffCount}</td>
                <td className="px-5 py-3.5 text-right">
                  <button onClick={() => setSelectedTenant(t.id)} className="text-indigo-600 hover:text-indigo-700 text-sm font-semibold inline-flex items-center gap-1">
                    <Eye size={14} /> View
                  </button>
                </td>
              </tr>
            ))}
            {tenants.length === 0 && (
              <tr><td colSpan={7} className="px-5 py-10 text-center text-slate-400 text-sm">No tenants yet</td></tr>
            )}
          </tbody>
        </table>
      </div>

      {showOnboard && <OnboardTenantModal onClose={() => setShowOnboard(false)} onDone={() => { setShowOnboard(false); load(); }} />}
      {selectedTenant && <TenantDetailModal tenantId={selectedTenant} onClose={() => setSelectedTenant(null)} onRefresh={load} />}
    </div>
  );
}

function OnboardTenantModal({ onClose, onDone }: { onClose: () => void; onDone: () => void }) {
  const [form, setForm] = useState({
    tenantName: '', subdomain: '', venueTypeDefault: '', planTier: '',
    ownerEmail: '', ownerPassword: '', firstVenueName: '', firstVenueType: '',
    countryCode: '', currencyCode: '', timeZone: '',
  });
  const [options, setOptions] = useState<{
    venueTypes: string[];
    plans: { planKey: string; displayName: string }[];
    currencies: { code: string; name: string }[];
    timeZones: string[];
  } | null>(null);
  const [error, setError] = useState('');
  const [optionsError, setOptionsError] = useState('');
  const [loadingOptions, setLoadingOptions] = useState(true);
  const [loading, setLoading] = useState(false);

  useEffect(() => {
    let active = true;
    api.get<typeof options>('/platform-admin/tenants/onboarding-options')
      .then(result => { if (active) setOptions(result); })
      .catch(err => { if (active) setOptionsError(err instanceof Error ? err.message : 'Could not load tenant setup options.'); })
      .finally(() => { if (active) setLoadingOptions(false); });
    return () => { active = false; };
  }, []);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    setLoading(true);
    try {
      await api.post('/platform-admin/tenants/onboard', {
        ...form,
        firstVenueName: form.firstVenueName || `${form.tenantName} - Main Venue`,
      });
      onDone();
    } catch (err: any) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  };

  const update = (key: string, value: string) => setForm(prev => ({ ...prev, [key]: value }));

  return (
    <Modal title="Onboard New Tenant" onClose={onClose}>
      <form onSubmit={handleSubmit} className="space-y-4">
        {error && <div role="alert" className="flex items-center gap-2 p-3 bg-red-50 border border-red-200 rounded-xl text-red-700 text-sm"><AlertCircle size={16} />{error}</div>}
        {optionsError && <div role="alert" className="flex items-center gap-2 p-3 bg-red-50 border border-red-200 rounded-xl text-red-700 text-sm"><AlertCircle size={16} />{optionsError}</div>}
        {loadingOptions && <p className="text-sm text-slate-500">Loading setup options…</p>}
        <p className="text-sm text-slate-600">Operating jurisdiction and currency are set for every tenant. Detailed payroll rules can be configured later when payroll is included in the tenant’s subscription.</p>
        <div className="grid grid-cols-2 gap-4">
          <Input label="Tenant Name" value={form.tenantName} onChange={v => update('tenantName', v)} required  aria-label="Tenant Name"/>
          <Input label="Subdomain" value={form.subdomain} onChange={v => update('subdomain', v)} required  aria-label="Subdomain"/>
          <label className="block text-sm font-medium text-slate-700">Plan
            <select value={form.planTier} onChange={e => update('planTier', e.target.value)} required disabled={loadingOptions || !options?.plans.length} className="mt-1.5 w-full rounded-lg border border-slate-200 px-3 py-2.5 text-sm">
              <option value="">Select a plan</option>
              {options?.plans.map(plan => <option key={plan.planKey} value={plan.planKey}>{plan.displayName}</option>)}
            </select>
          </label>
          <Select label="Default Venue Type" value={form.venueTypeDefault} onChange={v => update('venueTypeDefault', v)} options={options?.venueTypes ?? []}  aria-label="Venue Type Default"/>
          <Input label="Owner Email" value={form.ownerEmail} onChange={v => update('ownerEmail', v)} type="email" required  aria-label="Owner Email"/>
          <Input label="Owner Password" value={form.ownerPassword} onChange={v => update('ownerPassword', v)} type="password" required  aria-label="Owner Password"/>
          <Input label="First Venue Name" value={form.firstVenueName} onChange={v => update('firstVenueName', v)} placeholder="Leave blank for auto"  aria-label="Leave blank for auto"/>
          <Select label="First Venue Type" value={form.firstVenueType} onChange={v => update('firstVenueType', v)} options={options?.venueTypes ?? []} required  aria-label="First Venue Type"/>
          <label className="block text-sm font-medium text-slate-700">Operating jurisdiction (ISO 3166-1 alpha-2)
            <input value={form.countryCode} onChange={event => update('countryCode', event.target.value.toUpperCase())} placeholder="e.g. GH" required maxLength={2} pattern="[A-Za-z]{2}" className="mt-1.5 w-full rounded-lg border border-slate-200 px-3 py-2.5 text-sm" />
          </label>
          <label className="block text-sm font-medium text-slate-700">Operating currency
            <select value={form.currencyCode} onChange={e => update('currencyCode', e.target.value)} required disabled={loadingOptions || !options?.currencies.length} className="mt-1.5 w-full rounded-lg border border-slate-200 px-3 py-2.5 text-sm">
              <option value="">Select a currency</option>
              {options?.currencies.map(currency => <option key={currency.code} value={currency.code}>{currency.code} · {currency.name}</option>)}
            </select>
          </label>
          <label className="block text-sm font-medium text-slate-700">Time Zone
            <select value={form.timeZone} onChange={e => update('timeZone', e.target.value)} required disabled={loadingOptions || !options?.timeZones.length} className="mt-1.5 w-full rounded-lg border border-slate-200 px-3 py-2.5 text-sm">
              <option value="">Select a time zone</option>
              {options?.timeZones.map(timeZone => <option key={timeZone} value={timeZone}>{timeZone}</option>)}
            </select>
          </label>
        </div>
        <div className="flex justify-end gap-2 pt-2">
          <button type="button" onClick={onClose} className="px-4 py-2.5 text-slate-700 bg-slate-100 rounded-xl hover:bg-slate-200 text-sm font-medium">Cancel</button>
          <button type="submit" disabled={loading || loadingOptions || !!optionsError || !options?.plans.length || !options?.venueTypes.length || !options?.currencies.length} className="px-4 py-2.5 bg-indigo-600 text-white rounded-xl hover:bg-indigo-700 text-sm font-semibold disabled:opacity-50 shadow-xs">
            {loading ? 'Creating...' : 'Onboard Tenant'}
          </button>
        </div>
      </form>
    </Modal>
  );
}

function TenantDetailModal({ tenantId, onClose, onRefresh }: { tenantId: string; onClose: () => void; onRefresh: () => void }) {
  const [detail, setDetail] = useState<TenantDetail | null>(null);
  const [usage, setUsage] = useState<TenantUsage | null>(null);
  const [flags, setFlags] = useState<FeatureFlag[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    Promise.all([
      api.get<TenantDetail>(`/platform-admin/tenants/${tenantId}`),
      api.get<TenantUsage>(`/platform-admin/tenants/${tenantId}/usage`).catch(() => null),
      api.get<FeatureFlag[]>(`/platform-admin/tenants/${tenantId}/feature-flags`).catch(() => []),
    ]).then(([d, u, f]) => {
      setDetail(d);
      setUsage(u);
      setFlags(f);
    }).finally(() => setLoading(false));
  }, [tenantId]);

  const setStatus = async (status: string) => {
    await api.put(`/platform-admin/tenants/${tenantId}/status`, { status });
    onRefresh();
    setDetail(prev => prev ? { ...prev, status } : null);
  };

  const toggleFlag = async (key: string, enabled: boolean) => {
    await api.put(`/platform-admin/tenants/${tenantId}/feature-flags/${key}`, { enabled });
    setFlags(prev => {
      const existing = prev.find(f => f.featureKey === key);
      if (existing) return prev.map(f => f.featureKey === key ? { ...f, enabled } : f);
      return [...prev, { featureKey: key, enabled, updatedAt: new Date().toISOString() }];
    });
  };

  if (loading) return <Modal title="Loading..." onClose={onClose}><p className="text-slate-400">Loading tenant details...</p></Modal>;
  if (!detail) return <Modal title="Not Found" onClose={onClose}><p className="text-slate-400">Tenant not found.</p></Modal>;

  return (
    <Modal title={detail.name} onClose={onClose} wide>
      <div className="space-y-6">
        <div className="grid grid-cols-1 gap-3 text-sm min-[420px]:grid-cols-2 min-[420px]:gap-4">
          <div><span className="text-slate-400">Subdomain:</span> <span className="font-medium text-slate-700">{detail.subdomain}</span></div>
          <div><span className="text-slate-400">Plan:</span> <span className="font-medium text-slate-700">{detail.planTier}</span></div>
          <div><span className="text-slate-400">Status:</span> <span className={`text-[11px] px-2.5 py-0.5 rounded-full font-semibold ${statusColor(detail.status)}`}>{detail.status}</span></div>
          <div><span className="text-slate-400">Billing Email:</span> <span className="font-medium text-slate-700">{detail.billingEmail || '-'}</span></div>
          <div><span className="text-slate-400">Max Venues:</span> <span className="font-medium text-slate-700">{detail.maxVenues ?? 'Unlimited'}</span></div>
          <div><span className="text-slate-400">Max Staff:</span> <span className="font-medium text-slate-700">{detail.maxStaff ?? 'Unlimited'}</span></div>
        </div>

        {usage && (
          <div className="bg-slate-50 rounded-xl p-4 border border-slate-200/60">
            <h3 className="text-xs font-bold text-slate-500 uppercase tracking-wide mb-3 flex items-center gap-1.5"><Activity size={13} /> Usage (last 30 days)</h3>
            <div className="grid grid-cols-1 gap-3 text-sm min-[420px]:grid-cols-3 min-[420px]:gap-4">
              <div><span className="text-slate-400">Venues:</span> <span className="font-medium text-slate-700">{usage.venueCount}{usage.maxVenues ? ` / ${usage.maxVenues}` : ''}</span></div>
              <div><span className="text-slate-400">Staff:</span> <span className="font-medium text-slate-700">{usage.staffCount}{usage.maxStaff ? ` / ${usage.maxStaff}` : ''}</span></div>
              <div><span className="text-slate-400">Orders:</span> <span className="font-medium text-slate-700">{usage.ordersLast30Days}</span></div>
            </div>
          </div>
        )}

        <div>
          <h3 className="text-xs font-bold text-slate-500 uppercase tracking-wide mb-3">Status</h3>
          <div className="flex flex-wrap gap-2">
            {['active', 'suspended', 'maintenance', 'offboarded'].map(s => (
              <button key={s} onClick={() => setStatus(s)} className={`px-3 py-1.5 rounded-lg text-xs font-semibold transition-colors ${detail.status === s ? 'bg-indigo-600 text-white shadow-xs' : 'bg-slate-100 text-slate-600 hover:bg-slate-200'}`}>
                {s}
              </button>
            ))}
          </div>
        </div>

        <div>
          <h3 className="text-xs font-bold text-slate-500 uppercase tracking-wide mb-3">Feature Flags</h3>
          <div className="space-y-2">
            {['kitchen_display', 'online_ordering', 'loyalty_program', 'gift_cards', 'deliveries', 'reservations'].map(key => {
              const flag = flags.find(f => f.featureKey === key);
              const enabled = flag?.enabled ?? false;
              return (
                <div key={key} className="flex items-center justify-between py-1.5">
                  <span className="text-sm text-slate-600">{key.replace(/_/g, ' ')}</span>
                  <button onClick={() => toggleFlag(key, !enabled)} aria-label={key.replace(/_/g, ' ')} aria-pressed={enabled} className="inline-flex h-[var(--control-min-size)] w-[var(--control-min-size)] shrink-0 items-center justify-center">
                    <span aria-hidden="true" className={`inline-flex h-5 w-10 items-center rounded-full transition-colors ${enabled ? 'bg-indigo-500' : 'bg-slate-300'}`}>
                      <span className={`block h-4 w-4 transform rounded-full bg-white shadow-xs transition-transform ${enabled ? 'translate-x-5' : 'translate-x-0.5'}`} />
                    </span>
                  </button>
                </div>
              );
            })}
          </div>
        </div>
      </div>
    </Modal>
  );
}

// ============ ADMINS PAGE ============

import type { PlatformAdminSummary } from '../../lib/platformAdminTypes';

const PLATFORM_ADMIN_ROLES: { value: PlatformAdminRole; label: string; description: string }[] = [
  { value: 'SuperAdmin', label: 'Super Admin', description: 'Full platform access, including platform-admin role management.' },
  { value: 'Admin', label: 'Admin', description: 'Full platform operations/config access; cannot manage platform-admin roles.' },
  { value: 'SupportViewer', label: 'Support Viewer', description: 'Read-only platform access for support/audit visibility.' },
];

function platformAdminRoleLabel(role: PlatformAdminRole) {
  return PLATFORM_ADMIN_ROLES.find(r => r.value === role)?.label ?? role;
}

export function PlatformAdminAdminsPage() {
  const { admin: currentAdmin } = usePlatformAdminAuth();
  const canManageAdmins = currentAdmin?.role === 'SuperAdmin' || currentAdmin?.role === undefined;
  const [admins, setAdmins] = useState<PlatformAdminSummary[]>([]);
  const [loading, setLoading] = useState(true);
  const [showCreate, setShowCreate] = useState(false);

  const load = () => {
    setLoading(true);
    api.get<PlatformAdminSummary[]>('/platform-admin/admins').then(setAdmins).finally(() => setLoading(false));
  };

  useEffect(() => { load(); }, []);

  const deactivate = async (id: string) => {
    if (!await confirmAction('Deactivate this admin?')) return;
    try {
      await api.post(`/platform-admin/admins/${id}/deactivate`);
      load();
    } catch (err: any) {
      showError(err.message || 'Failed to deactivate admin');
    }
  };

  const updateRole = async (id: string, role: PlatformAdminRole) => {
    try {
      await api.put(`/platform-admin/admins/${id}/role`, { role });
      load();
    } catch (err: any) {
      showError(err.message || 'Failed to update admin role');
    }
  };

  if (loading) return <div className="text-center py-12 text-slate-400">Loading...</div>;

  return (
    <div className="space-y-5">
      <div className="flex items-center justify-between gap-4">
        <div>
          <p className="text-sm text-slate-500">{admins.length} platform admin(s)</p>
          <p className="text-xs text-slate-400 mt-1">Platform-admin access is separate from tenant staff roles and permissions.</p>
        </div>
        {canManageAdmins && (
          <button onClick={() => setShowCreate(true)} className="flex items-center gap-2 px-4 py-2.5 bg-indigo-600 text-white rounded-xl hover:bg-indigo-700 text-sm font-semibold shadow-xs shadow-indigo-200 transition">
            <Plus size={16} /> Create Admin
          </button>
        )}
      </div>

      <div className="bg-white rounded-2xl border border-slate-200/60 shadow-xs overflow-hidden">
        <table className="w-full text-sm">
          <thead className="bg-slate-50/80 border-b border-slate-200/60">
            <tr>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Email</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Role</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Status</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Created</th>
              <th className="text-right px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Actions</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {admins.map(a => (
              <tr key={a.id} className="hover:bg-slate-50/50 transition-colors">
                <td className="px-5 py-3.5 font-medium text-slate-800">{a.email}</td>
                <td className="px-5 py-3.5">
                  {canManageAdmins && a.isActive ? (
                    <select
                      value={a.role}
                      onChange={e => updateRole(a.id, e.target.value as PlatformAdminRole)}
                      className="text-xs border border-slate-200 rounded-lg px-2 py-1.5 bg-white text-slate-700"
                      aria-label={`Role for ${a.email}`}>
                      {PLATFORM_ADMIN_ROLES.map(r => <option key={r.value} value={r.value}>{r.label}</option>)}
                    </select>
                  ) : (
                    <span className="inline-flex items-center gap-1 text-[11px] px-2.5 py-0.5 rounded-full font-semibold bg-indigo-50 text-indigo-700">
                      <Shield size={11} /> {platformAdminRoleLabel(a.role)}
                    </span>
                  )}
                </td>
                <td className="px-5 py-3.5">
                  <span className={`text-[11px] px-2.5 py-0.5 rounded-full font-semibold ${a.isActive ? 'bg-emerald-50 text-emerald-700' : 'bg-slate-100 text-slate-500'}`}>
                    {a.isActive ? 'Active' : 'Inactive'}
                  </span>
                </td>
                <td className="px-5 py-3.5 text-slate-500">{new Date(a.createdAt).toLocaleDateString()}</td>
                <td className="px-5 py-3.5 text-right">
                  {canManageAdmins && a.isActive && (
                    <button onClick={() => deactivate(a.id)} className="text-red-600 hover:text-red-700 text-sm font-semibold">Deactivate</button>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      {showCreate && <CreateAdminModal onClose={() => setShowCreate(false)} onDone={() => { setShowCreate(false); load(); }} />}
    </div>
  );
}

function CreateAdminModal({ onClose, onDone }: { onClose: () => void; onDone: () => void }) {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [role, setRole] = useState<PlatformAdminRole>('Admin');
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    setLoading(true);
    try {
      await api.post('/platform-admin/admins', { email, password, role });
      onDone();
    } catch (err: any) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  };

  const selectedRole = PLATFORM_ADMIN_ROLES.find(r => r.value === role);

  return (
    <Modal title="Create Platform Admin" onClose={onClose}>
      <form onSubmit={handleSubmit} className="space-y-4">
        {error && <div role="alert" className="flex items-center gap-2 p-3 bg-red-50 border border-red-200 rounded-xl text-red-700 text-sm"><AlertCircle size={16} />{error}</div>}
        <Input label="Email" value={email} onChange={setEmail} type="email" required  aria-label="Email"/>
        <Input label="Password" value={password} onChange={setPassword} type="password" required  aria-label="Password"/>
        <div>
          <label className="block text-sm font-medium text-slate-700 mb-1">Platform Role
          <select value={role} onChange={e => setRole(e.target.value as PlatformAdminRole)} className="w-full px-3 py-2.5 border border-slate-200 rounded-xl text-sm focus:ring-2 focus:ring-indigo-500/20 focus:border-indigo-400 bg-white">
            {PLATFORM_ADMIN_ROLES.map(r => <option key={r.value} value={r.value}>{r.label}</option>)}
          </select></label>
          {selectedRole && <p className="text-xs text-slate-400 mt-1.5">{selectedRole.description}</p>}
        </div>
        <div className="bg-slate-50 border border-slate-200/60 rounded-xl p-3 text-xs text-slate-500">
          Platform-admin roles control only the platform back office. They do not grant tenant staff permissions.
        </div>
        <div className="flex justify-end gap-2 pt-2">
          <button type="button" onClick={onClose} className="px-4 py-2.5 text-slate-700 bg-slate-100 rounded-xl hover:bg-slate-200 text-sm font-medium">Cancel</button>
          <button type="submit" disabled={loading} className="px-4 py-2.5 bg-indigo-600 text-white rounded-xl hover:bg-indigo-700 text-sm font-semibold disabled:opacity-50 shadow-xs">
            {loading ? 'Creating...' : 'Create Admin'}
          </button>
        </div>
      </form>
    </Modal>
  );
}

// ============ AUDIT LOG PAGE ============

import type { AuditEntry } from '../../lib/platformAdminTypes';

export function PlatformAdminAuditLogPage() {
  const [entries, setEntries] = useState<AuditEntry[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    api.get<AuditEntry[]>('/platform-admin/audit-log', { limit: '200' }).then(setEntries).finally(() => setLoading(false));
  }, []);

  if (loading) return <div className="text-center py-12 text-slate-400">Loading...</div>;

  return (
    <div className="space-y-5">
      <p className="text-sm text-slate-500">{entries.length} recent entries</p>
      <div className="bg-white rounded-2xl border border-slate-200/60 shadow-xs overflow-hidden">
        <table className="w-full text-sm">
          <thead className="bg-slate-50/80 border-b border-slate-200/60">
            <tr>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Time</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Operation</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Table</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Tenant</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Admin</th>
              <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Details</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {entries.map(e => (
              <tr key={e.id} className="hover:bg-slate-50/50 transition-colors">
                <td className="px-5 py-3.5 text-slate-500 whitespace-nowrap text-xs">{new Date(e.occurredAt).toLocaleString()}</td>
                <td className="px-5 py-3.5"><span className="text-[11px] px-2.5 py-0.5 rounded-full bg-indigo-50 text-indigo-700 font-semibold">{e.operation}</span></td>
                <td className="px-5 py-3.5 text-slate-500 font-mono text-xs">{e.tableName}</td>
                <td className="px-5 py-3.5 text-slate-400 font-mono text-xs">{e.tenantId ? e.tenantId.slice(0, 8) + '...' : '-'}</td>
                <td className="px-5 py-3.5 text-slate-400 font-mono text-xs">{e.actorAdminId ? e.actorAdminId.slice(0, 8) + '...' : '-'}</td>
                <td className="px-5 py-3.5 text-slate-500 max-w-xs truncate text-xs" title={e.newData || ''}>{e.newData ? JSON.stringify(JSON.parse(e.newData)).slice(0, 80) : '-'}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}

// ============ PAYMENT GATEWAYS PAGE ============

import type { PaymentGatewayConfig } from '../../lib/platformAdminTypes';

const PROVIDERS = ['Eganow', 'Hubtel', 'Paystack'];

interface GatewayForm {
  purpose: 'collection' | 'third_party';
  provider: string;
  serviceLabel: string;
  apiBaseUrl: string;
  apiUsername: string;
  apiPassword: string;
  xAuth: string;
  webhookUrl: string;
  payoutApiUsername: string;
  payoutApiPassword: string;
  payoutXAuth: string;
}

interface SettlementDestination {
  configured: boolean;
  provider: string | null;
  partnerCode: string | null;
  accountType: 'bank' | 'momo' | null;
  accountName: string | null;
  accountNumberMasked: string | null;
  settlementMode: 'immediate' | 'accumulate';
  adminApproved: boolean;
}

interface SettlementPartner {
  paypartnerCode: string;
  transType: string;
  name: string | null;
}

const emptyForm: GatewayForm = { purpose: 'collection', provider: 'Eganow', serviceLabel: '', apiBaseUrl: '', apiUsername: '', apiPassword: '', xAuth: '', webhookUrl: '', payoutApiUsername: '', payoutApiPassword: '', payoutXAuth: '' };

export function PlatformAdminPaymentGatewaysPage() {
  const [tenants, setTenants] = useState<TenantSummary[]>([]);
  const [selectedTenantId, setSelectedTenantId] = useState<string>('');
  const [activePurpose, setActivePurpose] = useState<GatewayForm['purpose']>('collection');
  const [configs, setConfigs] = useState<PaymentGatewayConfig[]>([]);
  const [loading, setLoading] = useState(false);
  const [showForm, setShowForm] = useState(false);
  const [form, setForm] = useState<GatewayForm>(emptyForm);
  const [editId, setEditId] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [formError, setFormError] = useState('');
  const [settlementDestination, setSettlementDestination] = useState<SettlementDestination | null>(null);
  const [settlementPartners, setSettlementPartners] = useState<SettlementPartner[]>([]);
  const [settlementType, setSettlementType] = useState<'bank' | 'momo'>('momo');
  const [settlementPartnerCode, setSettlementPartnerCode] = useState('');
  const [settlementAccountName, setSettlementAccountName] = useState('');
  const [settlementAccountNumber, setSettlementAccountNumber] = useState('');
  const [settlementMode, setSettlementMode] = useState<'immediate' | 'accumulate'>('accumulate');
  const [settlementLoading, setSettlementLoading] = useState(false);
  const [settlementLoaded, setSettlementLoaded] = useState(false);
  const [settlementSaving, setSettlementSaving] = useState(false);
  const [settlementError, setSettlementError] = useState('');
  const [settlementMessage, setSettlementMessage] = useState('');
  const [settlementReload, setSettlementReload] = useState(0);

  useEffect(() => {
    api.get<TenantSummary[]>('/platform-admin/tenants').then(setTenants);
  }, []);

  const loadConfigs = () => {
    if (!selectedTenantId) { setConfigs([]); return; }
    setLoading(true);
    api.get<PaymentGatewayConfig[]>(`/platform-admin/tenants/${selectedTenantId}/payment-gateways`)
      .then(setConfigs).finally(() => setLoading(false));
  };

  useEffect(() => { loadConfigs(); }, [selectedTenantId]);
  useEffect(() => { setActivePurpose('collection'); }, [selectedTenantId]);
  useEffect(() => {
    if (!selectedTenantId) {
      setSettlementDestination(null);
      setSettlementPartners([]);
      setSettlementLoaded(false);
      return;
    }
    let active = true;
    setSettlementLoading(true);
    setSettlementLoaded(false);
    setSettlementDestination(null);
    setSettlementPartners([]);
    setSettlementError('');
    setSettlementMessage('');
    Promise.all([
      api.get<SettlementDestination>(`/platform-admin/payment-accounts/${selectedTenantId}/settlement-destination`),
      api.get<SettlementPartner[]>(`/platform-admin/payment-accounts/${selectedTenantId}/settlement-partners`),
    ])
      .then(([destination, partners]) => {
        if (!active) return;
        setSettlementDestination(destination);
        setSettlementPartners(partners);
        setSettlementType(destination.accountType || 'momo');
        setSettlementPartnerCode(destination.partnerCode || '');
        setSettlementAccountName(destination.accountName || '');
        setSettlementAccountNumber('');
        setSettlementMode(destination.settlementMode || 'accumulate');
        setSettlementLoaded(true);
      })
      .catch(error => {
        if (active) setSettlementError(error instanceof Error ? error.message : 'Could not load tenant settlement settings.');
      })
      .finally(() => { if (active) setSettlementLoading(false); });
    return () => { active = false; };
  }, [selectedTenantId, settlementReload]);

  const settlementPartnerAvailable = settlementPartners.some(partner =>
    partner.paypartnerCode === settlementPartnerCode
    && partner.transType.toLowerCase() === settlementType);

  const collectionConfigs = configs.filter(config => config.purpose === 'collection');
  const thirdPartyConfigs = configs.filter(config => config.purpose === 'third_party');

  const openAdd = (purpose: GatewayForm['purpose'] = 'collection') => {
    setActivePurpose(purpose);
    setForm({ ...emptyForm, purpose });
    setEditId(null); setFormError(''); setShowForm(true);
  };
  const openEdit = (c: PaymentGatewayConfig) => {
    setActivePurpose(c.purpose);
    setForm({ purpose: c.purpose, provider: c.provider, serviceLabel: c.serviceLabel || '', apiBaseUrl: c.apiBaseUrl || '', apiUsername: c.apiUsername || '', apiPassword: '', xAuth: '', webhookUrl: c.webhookUrl || '', payoutApiUsername: '', payoutApiPassword: '', payoutXAuth: '' });
    setEditId(c.id); setFormError(''); setShowForm(true);
  };

  const handleSave = async () => {
    if (!form.provider) { setFormError('Provider is required'); return; }
    setSaving(true); setFormError('');
    try {
      await api.put(`/platform-admin/tenants/${selectedTenantId}/payment-gateways`, {
        purpose: form.purpose,
        provider: form.provider,
        serviceLabel: form.serviceLabel || null,
        apiBaseUrl: form.apiBaseUrl || null,
        apiUsername: form.apiUsername || null,
        apiPassword: form.apiPassword || null,
        xAuth: form.xAuth || null,
        webhookUrl: form.webhookUrl || null,
        payoutApiUsername: form.payoutApiUsername || null,
        payoutApiPassword: form.payoutApiPassword || null,
        payoutXAuth: form.payoutXAuth || null,
      });
      setShowForm(false);
      loadConfigs();
      setSettlementReload(value => value + 1);
    } catch (err: any) {
      setFormError(err.message || 'Failed to save');
    } finally {
      setSaving(false);
    }
  };

  const saveSettlementDestination = async (event: FormEvent) => {
    event.preventDefault();
    if (!selectedTenantId) return;
    setSettlementSaving(true);
    setSettlementError('');
    setSettlementMessage('');
    try {
      const saved = await api.put<SettlementDestination>(
        `/platform-admin/payment-accounts/${selectedTenantId}/settlement-destination`,
        {
          partnerCode: settlementPartnerCode,
          accountType: settlementType,
          accountName: settlementAccountName.trim(),
          accountNumber: settlementAccountNumber.trim() || null,
          settlementMode,
        },
      );
      setSettlementDestination(saved);
      setSettlementAccountNumber('');
      setSettlementMessage('Default collection-settlement destination saved.');
    } catch (error) {
      setSettlementError(error instanceof Error ? error.message : 'Could not save tenant settlement destination.');
    } finally {
      setSettlementSaving(false);
    }
  };

  const handleDelete = async (configId: string) => {
    if (!await confirmAction('Delete this gateway configuration?')) return;
    try {
      await api.delete(`/platform-admin/tenants/${selectedTenantId}/payment-gateways/${configId}`);
      loadConfigs();
      setSettlementReload(value => value + 1);
    } catch (err: any) {
      showError(err.message || 'Failed to delete the gateway configuration.');
    }
  };

  const handleToggleActive = async (configId: string, currentActive: boolean) => {
    try {
      await api.post(`/platform-admin/tenants/${selectedTenantId}/payment-gateways/${configId}/active`, { isActive: !currentActive });
      loadConfigs();
      setSettlementReload(value => value + 1);
    } catch (err: any) {
      showError(err.message || 'Failed to update the gateway configuration.');
    }
  };

  const handleToggleThirdPartyActive = async (configId: string, currentActive: boolean) => {
    try {
      await api.post(`/platform-admin/tenants/${selectedTenantId}/payment-gateways/${configId}/third-party-active`, { isActive: !currentActive });
      loadConfigs();
    } catch (err: any) {
      showError(err.message || 'Failed to update the third-party payment gateway.');
    }
  };

  return (
    <div className="space-y-5">
      <div>
        <label className="block text-xs font-bold text-slate-500 uppercase tracking-wide mb-2">Select Tenant
        <select
          value={selectedTenantId}
          onChange={e => setSelectedTenantId(e.target.value)}
          className="w-full max-w-md px-3.5 py-2.5 border border-slate-300 rounded-xl text-sm focus:outline-hidden focus:ring-2 focus:ring-indigo-500 bg-white"
        >
          <option value="">Choose a tenant...</option>
          {tenants.map(t => <option key={t.id} value={t.id}>{t.name} ({t.subdomain})</option>)}
        </select></label>
      </div>

      {selectedTenantId && (
        <div className="workspace-tabs" role="tablist" aria-label="Tenant payment gateway configuration">
          <button
            type="button"
            role="tab"
            id="tenant-collection-tab"
            aria-selected={activePurpose === 'collection'}
            aria-controls="tenant-collection-panel"
            className="workspace-tab"
            onClick={() => setActivePurpose('collection')}
          >
            Customer Collections
          </button>
          <button
            type="button"
            role="tab"
            id="tenant-third-party-tab"
            aria-selected={activePurpose === 'third_party'}
            aria-controls="tenant-third-party-panel"
            className="workspace-tab"
            onClick={() => setActivePurpose('third_party')}
          >
            Third-Party Payouts
          </button>
        </div>
      )}

      {selectedTenantId && activePurpose === 'collection' && (
        <div id="tenant-collection-panel" role="tabpanel" aria-labelledby="tenant-collection-tab">
        <div className="bg-white rounded-2xl border border-slate-200/60 shadow-xs overflow-hidden">
          <div className="px-6 py-5 border-b border-slate-100 flex items-center justify-between">
            <div>
              <h2 className="text-base font-semibold text-slate-800">Payment Gateway Configurations</h2>
              <p className="text-xs text-slate-400 mt-0.5">Default payment API for customer orders and external collections.</p>
            </div>
            <button onClick={() => openAdd('collection')} className="flex items-center gap-2 px-4 py-2.5 bg-indigo-600 text-white rounded-xl hover:bg-indigo-700 text-sm font-semibold shadow-xs shadow-indigo-200 transition">
              <Plus size={16} /> Add Gateway
            </button>
          </div>
          {loading ? (
            <p className="px-6 py-10 text-center text-slate-400 text-sm">Loading...</p>
          ) : collectionConfigs.length === 0 ? (
            <p className="px-6 py-10 text-center text-slate-400 text-sm">No gateway configurations for this tenant. Click "Add Gateway" to create one.</p>
          ) : (
            <table className="w-full text-sm">
              <thead className="bg-slate-50/80 border-b border-slate-200/60">
                <tr>
                  <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Provider</th>
                  <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Label</th>
                  <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Username</th>
                  <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Secrets</th>
                  <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Webhook</th>
                  <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Status</th>
                  <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Actions</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {collectionConfigs.map(c => (
                  <tr key={c.id} className="hover:bg-slate-50/50 transition-colors">
                    <td className="px-5 py-3.5 font-medium text-slate-800">{c.provider}</td>
                    <td className="px-5 py-3.5 text-slate-500">{c.serviceLabel || '-'}</td>
                    <td className="px-5 py-3.5 text-slate-500 font-mono text-xs">{c.apiUsername || '-'}</td>
                    <td className="px-5 py-3.5 text-xs space-x-2">
                      <span className={c.hasApiPassword ? 'text-emerald-600' : 'text-slate-400'}>Pwd:{c.hasApiPassword ? '✓' : '✗'}</span>
                      <span className={c.hasXAuth ? 'text-emerald-600' : 'text-slate-400'}>XAuth:{c.hasXAuth ? '✓' : '✗'}</span>
                    </td>
                    <td className="px-5 py-3.5 text-slate-500 text-xs font-mono max-w-[150px] truncate" title={c.webhookUrl || ''}>{c.webhookUrl || '-'}</td>
                    <td className="px-5 py-3.5">
                      <button onClick={() => handleToggleActive(c.id, c.isActive)} className={`text-[11px] px-2.5 py-0.5 rounded-full font-semibold cursor-pointer transition ${c.isActive ? 'bg-emerald-50 text-emerald-700 hover:bg-emerald-100' : 'bg-slate-100 text-slate-500 hover:bg-slate-200'}`}>
                        {c.isActive ? 'Active' : 'Disabled'}
                      </button>
                    </td>
                    <td className="px-5 py-3.5 flex gap-2">
                      <button onClick={() => openEdit(c)} className="text-xs text-indigo-600 hover:text-indigo-800 font-semibold">Edit</button>
                      <button onClick={() => handleDelete(c.id)} className="text-xs text-red-500 hover:text-red-700 font-semibold">Delete</button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
        <section className="mt-5 rounded-2xl border border-slate-200 bg-white p-6 shadow-xs">
          <div className="mb-4">
            <h2 className="text-base font-semibold text-slate-800">Default collection-settlement destination</h2>
            <p className="mt-1 text-sm text-slate-500">
              Optional: set this tenant’s default destination for automatic settlement of confirmed customer collections. Settlement uses the tenant’s active collection gateway credentials.
            </p>
          </div>
          {settlementLoading ? (
            <p className="text-sm text-slate-500">Loading destination and supported providers…</p>
          ) : !settlementLoaded ? (
            <p role="alert" className="text-sm text-red-700">{settlementError}</p>
          ) : (
            <form onSubmit={saveSettlementDestination} className="grid gap-4 md:grid-cols-2 xl:grid-cols-3">
              {settlementDestination?.configured && (
                <div className="rounded-lg bg-slate-50 p-3 text-sm text-slate-700 md:col-span-2 xl:col-span-3">
                  Saved destination: {settlementDestination.accountName} · {settlementDestination.accountNumberMasked} · {settlementDestination.partnerCode} ({settlementDestination.provider})
                  {!settlementDestination.adminApproved && (
                    <p className="mt-1 text-amber-700">Existing destination needs Platform Admin approval. Saving these settings will authorize the selected settlement mode.</p>
                  )}
                </div>
              )}
              {settlementError && <p role="alert" className="text-sm text-red-700 md:col-span-2 xl:col-span-3">{settlementError}</p>}
              {settlementMessage && <p role="status" className="text-sm text-emerald-700 md:col-span-2 xl:col-span-3">{settlementMessage}</p>}
              <label className="block text-sm font-medium text-slate-700">
                Destination type
                <select
                  value={settlementType}
                  onChange={event => {
                    setSettlementType(event.target.value as 'bank' | 'momo');
                    setSettlementPartnerCode('');
                  }}
                  className="mt-1 w-full rounded-lg border border-slate-300 px-3 py-2"
                >
                  <option value="momo">Mobile money</option>
                  <option value="bank">Bank</option>
                </select>
              </label>
              <label className="block text-sm font-medium text-slate-700">
                Provider / bank
                <select
                  required
                  value={settlementPartnerCode}
                  onChange={event => setSettlementPartnerCode(event.target.value)}
                  className="mt-1 w-full rounded-lg border border-slate-300 px-3 py-2"
                >
                  <option value="">Select provider</option>
                  {settlementPartners
                    .filter(partner => partner.transType.toLowerCase() === settlementType)
                    .map(partner => (
                      <option key={partner.paypartnerCode} value={partner.paypartnerCode}>
                        {partner.name || partner.paypartnerCode}
                      </option>
                    ))}
                </select>
                {!settlementPartners.length && (
                  <span className="mt-1 block text-xs text-amber-700">Save and activate a collection gateway first to load supported providers.</span>
                )}
              </label>
              <label className="block text-sm font-medium text-slate-700">
                Account holder
                <input
                  required
                  maxLength={120}
                  value={settlementAccountName}
                  onChange={event => setSettlementAccountName(event.target.value)}
                  className="mt-1 w-full rounded-lg border border-slate-300 px-3 py-2"
                />
              </label>
              <label className="block text-sm font-medium text-slate-700">
                Account number
                <input
                  required={!settlementDestination?.configured}
                  maxLength={100}
                  autoComplete="off"
                  value={settlementAccountNumber}
                  onChange={event => setSettlementAccountNumber(event.target.value)}
                  placeholder={settlementDestination?.accountNumberMasked
                    ? `Saved ${settlementDestination.accountNumberMasked} - leave blank to keep`
                    : 'Bank or mobile-money number'}
                  className="mt-1 w-full rounded-lg border border-slate-300 px-3 py-2"
                />
              </label>
              <label className="block text-sm font-medium text-slate-700">
                Settlement
                <select
                  value={settlementMode}
                  onChange={event => setSettlementMode(event.target.value as 'immediate' | 'accumulate')}
                  className="mt-1 w-full rounded-lg border border-slate-300 px-3 py-2"
                >
                  <option value="immediate">Pay out each confirmed collection</option>
                  <option value="accumulate">Accumulate in Collection</option>
                </select>
              </label>
              <div className="flex items-end">
                <button
                  type="submit"
                  disabled={settlementSaving || !settlementPartnerCode || !settlementAccountName.trim()
                    || !settlementPartnerAvailable
                    || (!settlementDestination?.configured && !settlementAccountNumber.trim())}
                  className="w-full rounded-lg bg-indigo-600 px-4 py-2 text-sm font-medium text-white hover:bg-indigo-700 disabled:opacity-50"
                >
                  {settlementSaving ? 'Saving…' : 'Save destination'}
                </button>
              </div>
              <p className="text-xs text-slate-500 md:col-span-2 xl:col-span-3">
                Immediate settlement transfers each confirmed customer collection from Collection to Payout, then sends it to this destination. Accumulate keeps funds in Collection until you manually transfer and pay out.
              </p>
            </form>
          )}
        </section>
        </div>
      )}

      {selectedTenantId && activePurpose === 'third_party' && (
        <section id="tenant-third-party-panel" role="tabpanel" aria-labelledby="tenant-third-party-tab" className="bg-white rounded-2xl border border-slate-200/60 shadow-xs overflow-hidden">
          <div className="px-6 py-5 border-b border-slate-100 flex items-center justify-between gap-4">
            <div>
              <h2 className="text-base font-semibold text-slate-800">Third-Party Payments</h2>
              <p className="text-xs text-slate-400 mt-0.5">Beneficiary payouts use the tenant's business-wide payment API by default. Enable a dedicated API below to route salaries, suppliers, and other payouts separately; customer collections stay on the business-wide API.</p>
            </div>
            <button onClick={() => openAdd('third_party')} className="flex shrink-0 items-center gap-2 px-4 py-2.5 bg-indigo-600 text-white rounded-xl hover:bg-indigo-700 text-sm font-semibold shadow-xs shadow-indigo-200 transition">
              <Plus size={16} /> Add Payment Provider
            </button>
          </div>
          {loading ? (
            <p className="px-6 py-8 text-center text-slate-400 text-sm">Loading...</p>
          ) : thirdPartyConfigs.length === 0 ? (
            <p className="px-6 py-8 text-center text-slate-400 text-sm">No dedicated payout API is configured. Beneficiary payouts use the business-wide payment API when it is configured.</p>
          ) : (
            <div className="divide-y divide-slate-100">
              {thirdPartyConfigs.map(config => (
                <div key={config.id} className="flex flex-wrap items-center justify-between gap-4 px-6 py-4">
                  <div>
                    <div className="flex items-center gap-2">
                      <span className="font-semibold text-slate-800">{config.provider}</span>
                      {config.serviceLabel && <span className="text-xs text-slate-500">{config.serviceLabel}</span>}
                      <span className={`rounded-full px-2.5 py-0.5 text-[11px] font-semibold ${config.isThirdPartyPaymentActive ? 'bg-emerald-50 text-emerald-700' : 'bg-slate-100 text-slate-500'}`}>
                        {config.isThirdPartyPaymentActive
                          ? 'Dedicated payout API enabled'
                          : thirdPartyConfigs.some(item => item.isThirdPartyPaymentActive)
                            ? 'Not selected'
                            : 'Business-wide route selected'}
                      </span>
                    </div>
                    <p className="mt-1 text-xs text-slate-500">
                      Credentials: {config.hasApiPassword ? 'API key set' : 'API key missing'}
                      {config.provider === 'Hubtel' && ` · Disbursement account ${config.hasPayoutXAuth ? 'set' : 'missing'}`}
                    </p>
                    <p className="mt-1 text-xs text-slate-500">Beneficiary payout details may need updating when you switch providers.</p>
                  </div>
                  <div className="flex items-center gap-3">
                    <button onClick={() => handleToggleThirdPartyActive(config.id, config.isThirdPartyPaymentActive)} className="text-xs font-semibold text-indigo-600 hover:text-indigo-800">
                      {config.isThirdPartyPaymentActive ? 'Use business-wide API' : 'Use this API for payouts'}
                    </button>
                    <button onClick={() => openEdit(config)} className="text-xs font-semibold text-indigo-600 hover:text-indigo-800">Edit</button>
                    <button onClick={() => handleDelete(config.id)} className="text-xs font-semibold text-red-500 hover:text-red-700">Delete</button>
                  </div>
                </div>
              ))}
            </div>
          )}
        </section>
      )}

      {showForm && (
        <Modal title={form.purpose === 'third_party'
          ? editId ? 'Edit Third-Party Payment Gateway' : 'Add Third-Party Payment Gateway'
          : editId ? 'Edit Collection Gateway' : 'Add Collection Gateway'} onClose={() => setShowForm(false)}>
          <div className="space-y-4">
            {formError && <div role="alert" className="bg-red-50 border border-red-200 text-red-700 px-3 py-2 rounded-lg text-sm">{formError}</div>}
            <div>
              <label className="block text-xs font-semibold text-slate-500 uppercase tracking-wide mb-1.5">Provider
              <select value={form.provider} onChange={e => setForm(f => ({ ...f, provider: e.target.value }))} className="w-full px-3 py-2 border border-slate-300 rounded-xl text-sm focus:outline-hidden focus:ring-2 focus:ring-indigo-500 bg-white">
                {PROVIDERS.map(p => <option key={p} value={p}>{p}</option>)}
              </select></label>
            </div>
            <Input label="Service Label (optional)" value={form.serviceLabel} onChange={v => setForm(f => ({ ...f, serviceLabel: v }))} placeholder="e.g. USD 3DS" />
            {form.provider === 'Eganow' && <Input label="Production API Base URL" value={form.apiBaseUrl} onChange={v => setForm(f => ({ ...f, apiBaseUrl: v }))} placeholder="https://your-production-eganow-host" />}
            <Input label={form.provider === 'Hubtel' ? 'API ID' : 'API Username'} value={form.apiUsername} onChange={v => setForm(f => ({ ...f, apiUsername: v }))} placeholder={editId ? '(leave blank to keep current)' : ''} />
            <Input label={form.provider === 'Hubtel' ? 'API Key' : form.provider === 'Paystack' ? 'Secret Key' : 'API Password'} value={form.apiPassword} onChange={v => setForm(f => ({ ...f, apiPassword: v }))} type="password" placeholder={editId ? '(leave blank to keep current)' : ''} />
            {(form.provider !== 'Hubtel' || form.purpose === 'collection') && <Input label={form.provider === 'Hubtel' ? 'Merchant Account Number' : 'X-Auth'} value={form.xAuth} onChange={v => setForm(f => ({ ...f, xAuth: v }))} type="password" placeholder={editId ? '(leave blank to keep current)' : form.provider === 'Hubtel' ? 'Merchant account number (POS sales #)' : form.provider === 'Eganow' ? 'x-Auth value' : ''} />}
            {form.purpose === 'third_party' && form.provider === 'Hubtel' && <Input label="Disbursement Merchant Account Number" value={form.payoutXAuth} onChange={v => setForm(f => ({ ...f, payoutXAuth: v }))} type="password" placeholder={editId ? '(leave blank to keep current)' : 'Hubtel send-money merchant account'} />}
            <Input label="Webhook URL" value={form.webhookUrl} onChange={v => setForm(f => ({ ...f, webhookUrl: v }))} placeholder="https://..." />
            <div className="flex gap-3 pt-2">
              <button onClick={handleSave} disabled={saving} className="flex-1 py-2.5 bg-indigo-600 text-white rounded-xl hover:bg-indigo-700 text-sm font-semibold disabled:opacity-50">
                {saving ? 'Saving...' : editId ? 'Update' : 'Create'}
              </button>
              <button onClick={() => setShowForm(false)} className="px-5 py-2.5 border border-slate-300 rounded-xl text-sm font-semibold text-slate-600 hover:bg-slate-50">Cancel</button>
            </div>
          </div>
        </Modal>
      )}
    </div>
  );
}

// ============ INTEGRATIONS PAGE ============

const INTEGRATION_TYPES = ['Email', 'Sms', 'Map', 'Webhook'];
const PROVIDERS_BY_TYPE: Record<string, string[]> = {
  Email: ['SMTP', 'SendGrid', 'Lettr'],
  Sms: ['Twilio'],
  Map: ['GoogleMaps'],
  Webhook: ['Custom'],
};

interface IntegrationForm {
  integrationType: string;
  provider: string;
  configFields: Record<string, string>;
}

const CONFIG_FIELDS_BY_PROVIDER: Record<string, { key: string; label: string; type?: string }[]> = {
  SMTP: [
    { key: 'host', label: 'SMTP Host' },
    { key: 'port', label: 'Port' },
    { key: 'username', label: 'Username' },
    { key: 'password', label: 'Password', type: 'password' },
    { key: 'fromAddress', label: 'From Address' },
  ],
  SendGrid: [
    { key: 'apiKey', label: 'API Key', type: 'password' },
    { key: 'fromAddress', label: 'From Address' },
  ],
  Lettr: [
    { key: 'apiKey', label: 'Lettr API Key', type: 'password' },
    { key: 'fromAddress', label: 'Verified From Address', type: 'email' },
    { key: 'fromName', label: 'From Name' },
  ],
  Twilio: [
    { key: 'accountSid', label: 'Account SID' },
    { key: 'authToken', label: 'Auth Token', type: 'password' },
    { key: 'fromPhoneNumber', label: 'From Phone Number' },
  ],
  GoogleMaps: [
    { key: 'apiKey', label: 'API Key', type: 'password' },
  ],
  Custom: [
    { key: 'url', label: 'Webhook URL' },
    { key: 'secret', label: 'Secret', type: 'password' },
  ],
};

export function PlatformAdminIntegrationsPage() {
  const [tenants, setTenants] = useState<TenantSummary[]>([]);
  const [selectedTenantId, setSelectedTenantId] = useState<string>('');
  const [configs, setConfigs] = useState<IntegrationConfig[]>([]);
  const [loading, setLoading] = useState(false);
  const [showForm, setShowForm] = useState(false);
  const [form, setForm] = useState<IntegrationForm>({ integrationType: 'Email', provider: 'SMTP', configFields: {} });
  const [editId, setEditId] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [formError, setFormError] = useState('');

  useEffect(() => {
    api.get<TenantSummary[]>('/platform-admin/tenants').then(setTenants);
  }, []);

  const loadConfigs = () => {
    if (!selectedTenantId) { setConfigs([]); return; }
    setLoading(true);
    api.get<IntegrationConfig[]>(`/platform-admin/tenants/${selectedTenantId}/integrations`)
      .then(setConfigs).finally(() => setLoading(false));
  };

  useEffect(() => { loadConfigs(); }, [selectedTenantId]);

  const openAdd = () => {
    const type = INTEGRATION_TYPES[0] as string;
    const provider = PROVIDERS_BY_TYPE[type]?.[0] ?? '';
    setForm({ integrationType: type, provider, configFields: {} });
    setEditId(null); setFormError(''); setShowForm(true);
  };

  const openEdit = (c: IntegrationConfig) => {
    const fields: Record<string, string> = {};
    if (c.configJson) {
      Object.entries(c.configJson).forEach(([k, v]) => {
        if (k !== 'apiKey' && k !== 'password' && k !== 'authToken') {
          fields[k] = String(v);
        }
      });
    }
    setForm({ integrationType: c.integrationType, provider: c.provider, configFields: fields });
    setEditId(c.id); setFormError(''); setShowForm(true);
  };

  const handleTypeChange = (type: string) => {
    const provider = PROVIDERS_BY_TYPE[type]?.[0] ?? '';
    setForm({ integrationType: type, provider, configFields: {} });
  };

  const handleSave = async () => {
    if (!form.integrationType || !form.provider) { setFormError('Type and provider are required'); return; }
    if (!editId && form.provider === 'Lettr' &&
      (!form.configFields.apiKey?.trim() || !form.configFields.fromAddress?.trim())) {
      setFormError('Lettr API Key and verified From Address are required.');
      return;
    }
    setSaving(true); setFormError('');
    try {
      await api.put(`/platform-admin/tenants/${selectedTenantId}/integrations`, {
        integrationType: form.integrationType,
        provider: form.provider,
        configJson: form.configFields,
      });
      setShowForm(false);
      loadConfigs();
    } catch (err: any) {
      setFormError(err.message || 'Failed to save');
    } finally {
      setSaving(false);
    }
  };

  const handleDelete = async (configId: string) => {
    if (!await confirmAction('Delete this integration configuration?')) return;
    try {
      await api.delete(`/platform-admin/tenants/${selectedTenantId}/integrations/${configId}`);
      loadConfigs();
    } catch (err: any) {
      showError(err.message || 'Failed to delete the integration configuration.');
    }
  };

  const handleToggleActive = async (configId: string, currentActive: boolean) => {
    try {
      await api.post(`/platform-admin/tenants/${selectedTenantId}/integrations/${configId}/active`, { isActive: !currentActive });
      loadConfigs();
    } catch (err: any) {
      showError(err.message || 'Failed to update the integration configuration.');
    }
  };

  const configFieldDefs = CONFIG_FIELDS_BY_PROVIDER[form.provider] ?? [];

  return (
    <div className="space-y-5">
      <PlatformStorefrontChannelsPanel />
      <div>
        <label className="block text-xs font-bold text-slate-500 uppercase tracking-wide mb-2">Select Tenant
        <select
          value={selectedTenantId}
          onChange={e => setSelectedTenantId(e.target.value)}
          className="w-full max-w-md px-3.5 py-2.5 border border-slate-300 rounded-xl text-sm focus:outline-hidden focus:ring-2 focus:ring-indigo-500 bg-white"
        >
          <option value="">Choose a tenant...</option>
          {tenants.map(t => <option key={t.id} value={t.id}>{t.name} ({t.subdomain})</option>)}
        </select></label>
      </div>

      {selectedTenantId && (
        <div className="bg-white rounded-2xl border border-slate-200/60 shadow-xs overflow-hidden">
          <div className="px-6 py-5 border-b border-slate-100 flex items-center justify-between">
            <div>
              <h2 className="text-base font-semibold text-slate-800">Integration Configurations</h2>
              <p className="text-xs text-slate-400 mt-0.5">Email, SMS, Maps, Webhooks for this tenant</p>
            </div>
            <button onClick={openAdd} className="flex items-center gap-2 px-4 py-2.5 bg-indigo-600 text-white rounded-xl hover:bg-indigo-700 text-sm font-semibold shadow-xs shadow-indigo-200 transition">
              <Plus size={16} /> Add Integration
            </button>
          </div>
          {loading ? (
            <p className="px-6 py-10 text-center text-slate-400 text-sm">Loading...</p>
          ) : configs.length === 0 ? (
            <p className="px-6 py-10 text-center text-slate-400 text-sm">No integration configurations. Click "Add Integration" to create one.</p>
          ) : (
            <table className="w-full text-sm">
              <thead className="bg-slate-50/80 border-b border-slate-200/60">
                <tr>
                  <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Type</th>
                  <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Provider</th>
                  <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Config</th>
                  <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Status</th>
                  <th className="text-left px-5 py-3.5 font-semibold text-slate-500 text-xs uppercase tracking-wide">Actions</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {configs.map(c => (
                  <tr key={c.id} className="hover:bg-slate-50/50 transition-colors">
                    <td className="px-5 py-3.5 font-medium text-slate-800">{c.integrationType}</td>
                    <td className="px-5 py-3.5 text-slate-500">{c.provider}</td>
                    <td className="px-5 py-3.5 text-xs text-slate-500 font-mono max-w-[250px] truncate" title={JSON.stringify(c.configJson)}>
                      {Object.keys(c.configJson || {}).join(', ') || '-'}
                    </td>
                    <td className="px-5 py-3.5">
                      <button onClick={() => handleToggleActive(c.id, c.isActive)} className={`text-[11px] px-2.5 py-0.5 rounded-full font-semibold cursor-pointer transition ${c.isActive ? 'bg-emerald-50 text-emerald-700 hover:bg-emerald-100' : 'bg-slate-100 text-slate-500 hover:bg-slate-200'}`}>
                        {c.isActive ? 'Active' : 'Disabled'}
                      </button>
                    </td>
                    <td className="px-5 py-3.5 flex gap-2">
                      <button onClick={() => openEdit(c)} className="text-xs text-indigo-600 hover:text-indigo-800 font-semibold">Edit</button>
                      <button onClick={() => handleDelete(c.id)} className="text-xs text-red-500 hover:text-red-700 font-semibold">Delete</button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
      )}

      {showForm && (
        <Modal title={editId ? 'Edit Integration' : 'Add Integration'} onClose={() => setShowForm(false)}>
          <div className="space-y-4">
            {formError && <div role="alert" className="bg-red-50 border border-red-200 text-red-700 px-3 py-2 rounded-lg text-sm">{formError}</div>}
            <div>
              <label className="block text-xs font-semibold text-slate-500 uppercase tracking-wide mb-1.5">Integration Type
              <select value={form.integrationType} onChange={e => handleTypeChange(e.target.value)} className="w-full px-3 py-2 border border-slate-300 rounded-xl text-sm focus:outline-hidden focus:ring-2 focus:ring-indigo-500 bg-white" disabled={!!editId}>
                {INTEGRATION_TYPES.map(t => <option key={t} value={t}>{t}</option>)}
              </select></label>
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-500 uppercase tracking-wide mb-1.5">Provider
              <select value={form.provider} onChange={e => setForm(f => ({ ...f, provider: e.target.value, configFields: {} }))} className="w-full px-3 py-2 border border-slate-300 rounded-xl text-sm focus:outline-hidden focus:ring-2 focus:ring-indigo-500 bg-white" disabled={!!editId}>
                {(PROVIDERS_BY_TYPE[form.integrationType] ?? []).map(p => <option key={p} value={p}>{p}</option>)}
              </select></label>
            </div>
            {configFieldDefs.map(field => (
              <Input
                key={field.key}
                label={field.label}
                value={form.configFields[field.key] ?? ''}
                onChange={v => setForm(f => ({ ...f, configFields: { ...f.configFields, [field.key]: v } }))}
                type={field.type ?? 'text'}
                placeholder={editId ? '(leave blank to keep current)' : ''}
               aria-label={editId ? '(leave blank to keep current)' : ''}/>
            ))}
            <div className="flex gap-3 pt-2">
              <button onClick={handleSave} disabled={saving} className="flex-1 py-2.5 bg-indigo-600 text-white rounded-xl hover:bg-indigo-700 text-sm font-semibold disabled:opacity-50">
                {saving ? 'Saving...' : editId ? 'Update' : 'Create'}
              </button>
              <button onClick={() => setShowForm(false)} className="px-5 py-2.5 border border-slate-300 rounded-xl text-sm font-semibold text-slate-600 hover:bg-slate-50">Cancel</button>
            </div>
          </div>
        </Modal>
      )}
    </div>
  );
}

// ============ SETTINGS PAGE ============

export function PlatformAdminSettingsPage() {
  return (
    <div className="space-y-5">
      <Link to="/admin/marketplace-page" className="block rounded-2xl border border-indigo-200 bg-indigo-50 p-5 transition hover:border-indigo-300 hover:bg-indigo-100/70">
        <h2 className="text-base font-semibold text-indigo-950 mb-1">Marketplace page builder</h2>
        <p className="text-sm text-indigo-800">Configure the public directory layout, storefront cards, responsive grid, and visual effects.</p>
      </Link>
      <div className="bg-white rounded-2xl border border-slate-200/60 shadow-xs p-6">
        <h2 className="text-base font-semibold text-slate-800 mb-1">Platform Settings</h2>
        <p className="text-sm text-slate-400 mb-5">Platform admin control center configuration.</p>
        <div className="space-y-0">
          <div className="flex items-center justify-between py-3 border-b border-slate-100">
            <span className="text-sm text-slate-600">API Base URL</span>
            <span className="text-sm font-mono text-slate-500 bg-slate-50 px-2 py-0.5 rounded-sm">/api/v1/platform-admin</span>
          </div>
          <div className="flex items-center justify-between py-3 border-b border-slate-100">
            <span className="text-sm text-slate-600">Auth Scheme</span>
            <span className="text-sm text-slate-500">JWT (token_type: platform_admin)</span>
          </div>
          <div className="flex items-center justify-between py-3">
            <span className="text-sm text-slate-600">Environment</span>
            <span className="text-[11px] px-2.5 py-0.5 rounded-full font-semibold bg-indigo-50 text-indigo-700">Production</span>
          </div>
        </div>
      </div>
    </div>
  );
}

// ============ SHARED COMPONENTS ============

function Modal({ title, onClose, children, wide }: { title: string; onClose: () => void; children: React.ReactNode; wide?: boolean }) {
  return <SharedModal title={title} onClose={onClose} wide={wide}>{children}</SharedModal>;
}

function Input({ label, value, onChange, type = 'text', required, placeholder }: {
  label: string; value: string; onChange: (v: string) => void; type?: string; required?: boolean; placeholder?: string;
}) {
  const id = useId();
  return (
    <div>
      <label htmlFor={id} className="block text-xs font-semibold text-slate-500 uppercase tracking-wide mb-1.5">{label}</label>
      <input id={id} type={type} value={value} onChange={e => onChange(e.target.value)} className="w-full px-3 py-2 border border-slate-300 rounded-xl text-sm focus:outline-hidden focus:ring-2 focus:ring-indigo-500 focus:border-transparent" required={required} placeholder={placeholder} />
    </div>
  );
}

function Select({ label, value, onChange, options, required = false }: { label: string; value: string; onChange: (v: string) => void; options: string[]; required?: boolean }) {
  const id = useId();
  return (
    <div>
      <label htmlFor={id} className="block text-xs font-semibold text-slate-500 uppercase tracking-wide mb-1.5">{label}</label>
      <select id={id} value={value} onChange={e => onChange(e.target.value)} required={required} className="w-full px-3 py-2 border border-slate-300 rounded-xl text-sm focus:outline-hidden focus:ring-2 focus:ring-indigo-500 bg-white">
        <option value="">{required ? 'Select an option' : 'No default'}</option>
        {options.map(o => <option key={o} value={o}>{o}</option>)}
      </select>
    </div>
  );
}
