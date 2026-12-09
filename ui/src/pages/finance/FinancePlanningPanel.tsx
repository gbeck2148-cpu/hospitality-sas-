import { useCallback, useEffect, useMemo, useState } from 'react';
import {
  financeApi,
  inventoryApi,
  type FinanceAccountDto,
  type FinanceBudgetSummaryDto,
  type FinanceBudgetVarianceDto,
  type FinanceForecastDto,
  type FinanceJournalDetail,
  type FinanceLaborAnalysisDto,
  type FinanceReforecastDto,
  type FinanceScenarioDto,
  type InventoryCogsReportDto,
} from '../../lib/services';
import { EmptyState, LoadingSpinner } from '../../components/shared';

type Props = {
  venueId?: string;
  accounts: FinanceAccountDto[];
  isOwner: boolean;
};

function monthValue(date: Date) {
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}`;
}

function monthStart(value: string) {
  return value ? `${value}-01` : '';
}

function formatAmount(value: number | null | undefined) {
  return value == null
    ? 'Not allocated'
    : new Intl.NumberFormat(undefined, { maximumFractionDigits: 2 }).format(value);
}

export function FinancePlanningPanel({ venueId, accounts, isOwner }: Props) {
  const [budgets, setBudgets] = useState<FinanceBudgetSummaryDto[]>([]);
  const [selectedBudgetId, setSelectedBudgetId] = useState('');
  const [variance, setVariance] = useState<FinanceBudgetVarianceDto | null>(null);
  const [forecasts, setForecasts] = useState<FinanceForecastDto[]>([]);
  const [scenarios, setScenarios] = useState<FinanceScenarioDto[]>([]);
  const [labor, setLabor] = useState<FinanceLaborAnalysisDto | null>(null);
  const [cogs, setCogs] = useState<InventoryCogsReportDto | null>(null);
  const [priceAlerts, setPriceAlerts] = useState<{ id: string; name: string; previousUnitCost: number; latestUnitCost: number; changePercent: number }[]>([]);
  const [reforecastResult, setReforecastResult] = useState<FinanceReforecastDto | null>(null);
  const [journalDetails, setJournalDetails] = useState<Record<string, FinanceJournalDetail>>({});
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [budgetForm, setBudgetForm] = useState({
    name: `${new Date().getFullYear()} operating budget`,
    fiscalYear: String(new Date().getFullYear()),
    baselineFrom: `${new Date().getFullYear() - 1}-01`,
    baselineTo: `${new Date().getFullYear() - 1}-12`,
    includeProvisional: false,
    acknowledgement: '',
  });
  const [lineForm, setLineForm] = useState({
    period: `${new Date().getFullYear()}-01`,
    accountId: '',
    departmentId: '',
    amount: '',
    driverType: 'Manual',
    quantity: '',
    rate: '',
    commentary: '',
  });
  const [decisionComment, setDecisionComment] = useState('');
  const currentMonth = new Date();
  const previousMonth = new Date(currentMonth.getFullYear(), currentMonth.getMonth() - 1, 1);
  const [forecastForm, setForecastForm] = useState({
    name: 'Monthly operating forecast',
    measure: 'Revenue',
    accountId: '',
    dataFrom: monthValue(new Date(previousMonth.getFullYear(), previousMonth.getMonth() - 5, 1)),
    dataTo: monthValue(previousMonth),
    windowSize: '3',
    horizon: '3',
    includeProvisional: false,
    acknowledgement: '',
    method: 'MovingAverage',
  });
  const [scenarioForm, setScenarioForm] = useState({
    name: 'Operating sensitivity',
    revenuePriceChangePercent: '0',
    occupancyChangePercent: '0',
    wageCostChangePercent: '0',
    supplierCostChangePercent: '0',
    wageAccountId: '',
    supplierAccountId: '',
  });
  const [analysisRange, setAnalysisRange] = useState({
    from: `${new Date().getFullYear()}-01-01`,
    to: new Date().toISOString().slice(0, 10),
  });
  const [reforecastThrough, setReforecastThrough] = useState(monthValue(previousMonth));
  const [reforecastReason, setReforecastReason] = useState('');
  const [reforecastHorizon, setReforecastHorizon] = useState('3');
  const [includeProvisionalReforecast, setIncludeProvisionalReforecast] = useState(false);

  const pnlAccounts = useMemo(
    () => accounts.filter(account => account.accountType === 'Revenue' || account.accountType === 'Expense'),
    [accounts],
  );
  const selectedBudget = budgets.find(item => item.id === selectedBudgetId) ?? null;

  const refresh = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const [budgetRows, forecastRows, scenarioRows] = await Promise.all([
        financeApi.planningBudgets({ venueId }),
        financeApi.planningForecasts(venueId),
        financeApi.planningScenarios(venueId),
      ]);
      setBudgets(budgetRows);
      setForecasts(forecastRows);
      setScenarios(scenarioRows);
      setSelectedBudgetId(current => budgetRows.some(item => item.id === current)
        ? current
        : budgetRows[0]?.id ?? '');
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'Planning data could not be loaded.');
    } finally {
      setLoading(false);
    }
  }, [venueId]);

  useEffect(() => { void refresh(); }, [refresh]);

  const loadVariance = useCallback(async () => {
    if (!selectedBudgetId) {
      setVariance(null);
      return;
    }
    try {
      setVariance(await financeApi.planningBudgetVariance(selectedBudgetId));
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'Budget variance could not be loaded.');
      setVariance(null);
    }
  }, [selectedBudgetId]);

  useEffect(() => { void loadVariance(); }, [loadVariance]);

  const withSaving = async (action: () => Promise<void>, successMessage: string) => {
    setSaving(true);
    setError(null);
    setNotice(null);
    try {
      await action();
      await refresh();
      setNotice(successMessage);
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'The planning action could not be completed.');
    } finally {
      setSaving(false);
    }
  };

  const createBudget = () => withSaving(async () => {
    const result = await financeApi.createPlanningBudget({
      venueId: venueId ?? null,
      fiscalYear: Number(budgetForm.fiscalYear),
      name: budgetForm.name.trim(),
      basedOnVersionId: null,
      driversJson: '{}',
      baselineFrom: monthStart(budgetForm.baselineFrom),
      baselineTo: monthStart(budgetForm.baselineTo),
      includeProvisional: budgetForm.includeProvisional,
      provisionalAcknowledgement: budgetForm.acknowledgement.trim() || null,
    });
    setSelectedBudgetId(result.id);
  }, 'Draft budget created with its period trust snapshot.');

  const saveLine = () => withSaving(async () => {
    if (!selectedBudget || !lineForm.accountId || !lineForm.period) {
      throw new Error('Choose a budget, period and account before saving a line.');
    }
    const driverInputs: Record<string, number> = {};
    if (lineForm.driverType === 'CoversAverageCheck') {
      driverInputs.covers = Number(lineForm.quantity);
      driverInputs.averageCheck = Number(lineForm.rate);
    } else if (lineForm.driverType === 'OccupancyAverageRate') {
      driverInputs.occupiedRooms = Number(lineForm.quantity);
      driverInputs.averageRate = Number(lineForm.rate);
    } else if (lineForm.driverType === 'HoursWageRate') {
      driverInputs.hours = Number(lineForm.quantity);
      driverInputs.wageRate = Number(lineForm.rate);
    }
    await financeApi.savePlanningBudgetLine(selectedBudget.id, {
      periodStart: monthStart(lineForm.period),
      accountId: lineForm.accountId,
      departmentId: lineForm.departmentId || null,
      amount: Number(lineForm.amount || 0),
      driverType: lineForm.driverType,
      driverInputs,
      commentary: lineForm.commentary.trim() || null,
    });
    setNotice('Budget line saved.');
  }, 'Budget line saved.');

  const submitBudget = () => selectedBudget && withSaving(async () => {
    await financeApi.submitPlanningBudget(selectedBudget.id, decisionComment.trim() || null);
    setDecisionComment('');
  }, 'Budget sent for approval.');

  const decideBudget = (approve: boolean) => selectedBudget && withSaving(async () => {
    if (!decisionComment.trim()) throw new Error('Enter a comment for the approval decision.');
    await financeApi.decidePlanningBudget(selectedBudget.id, approve, decisionComment.trim());
    setDecisionComment('');
  }, approve ? 'Budget approved.' : 'Budget returned to Draft.');

  const lockBudget = () => selectedBudget && withSaving(async () => {
    await financeApi.lockPlanningBudget(selectedBudget.id);
  }, 'Budget locked.');

  const createForecast = () => withSaving(async () => {
    await financeApi.createPlanningForecast({
      venueId: venueId ?? null,
      accountId: forecastForm.measure === 'Account' ? forecastForm.accountId || null : null,
      name: forecastForm.name.trim(),
      measure: forecastForm.measure,
      dataFrom: monthStart(forecastForm.dataFrom),
      dataTo: monthStart(forecastForm.dataTo),
      windowSize: Number(forecastForm.windowSize),
      horizon: Number(forecastForm.horizon),
      includeProvisional: forecastForm.includeProvisional,
      provisionalAcknowledgement: forecastForm.acknowledgement.trim() || null,
      method: forecastForm.method,
    });
  }, 'Forecast created and stored with its readiness snapshot.');

  const exportBudget = () => selectedBudget && withSaving(async () => {
    const blob = await financeApi.exportPlanningBudget(selectedBudget.id);
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement('a');
    anchor.href = url;
    anchor.download = `budget-${selectedBudget.id}.csv`;
    anchor.click();
    URL.revokeObjectURL(url);
  }, 'Budget CSV exported.');

  const importBudget = (file: File | undefined) => selectedBudget && file && withSaving(async () => {
    if (file.size > 2_000_000) throw new Error('CSV must be no larger than 2 MB.');
    const csv = await file.text();
    const imported = await financeApi.importPlanningBudget(selectedBudget.id, csv);
    await loadVariance();
    setNotice(`${imported} budget lines imported.`);
  }, 'Budget CSV imported.');

  const createScenario = () => selectedBudget && withSaving(async () => {
    if (!scenarioForm.name.trim()) throw new Error('Enter a scenario name.');
    await financeApi.createPlanningScenario({
      budgetVersionId: selectedBudget.id,
      name: scenarioForm.name.trim(),
      revenuePriceChangePercent: Number(scenarioForm.revenuePriceChangePercent),
      occupancyChangePercent: Number(scenarioForm.occupancyChangePercent),
      wageCostChangePercent: Number(scenarioForm.wageCostChangePercent),
      supplierCostChangePercent: Number(scenarioForm.supplierCostChangePercent),
      wageAccountIds: scenarioForm.wageAccountId ? [scenarioForm.wageAccountId] : [],
      supplierAccountIds: scenarioForm.supplierAccountId ? [scenarioForm.supplierAccountId] : [],
    });
  }, 'Scenario saved against the approved budget.');

  const loadLaborAndCogs = () => withSaving(async () => {
    const [laborReport, cogsReport, movementReport] = await Promise.all([
      financeApi.planningLabor(analysisRange.from, analysisRange.to, venueId),
      inventoryApi.getCogs(analysisRange.from, analysisRange.to, venueId),
      inventoryApi.getPriceMovement(venueId),
    ]);
    setLabor(laborReport);
    setCogs(cogsReport);
    setPriceAlerts(movementReport.alerts);
  }, 'Labor and food-cost analysis refreshed from payroll, posted GL and inventory data.');

  const createReforecast = (forecast: FinanceForecastDto) => withSaving(async () => {
    const result = await financeApi.reforecast(forecast.id, {
      dataTo: monthStart(reforecastThrough),
      horizon: Number(reforecastHorizon),
      includeProvisional: includeProvisionalReforecast,
      provisionalAcknowledgement: reforecastReason.trim() || null,
    });
    setReforecastResult(result);
  }, 'Rolling reforecast saved with actuals to date and a forecast for the remainder.');

  const loadJournal = async (id: string) => {
    try {
      const journal = await financeApi.journal(id);
      setJournalDetails(current => ({ ...current, [id]: journal }));
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'Journal detail could not be loaded.');
    }
  };

  if (loading) return <LoadingSpinner message="Loading budgets and forecasts..." />;

  return (
    <section className="space-y-6">
      {error && <div role="alert" className="rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-800">{error}</div>}
      {notice && <div role="status" className="rounded-lg border border-green-200 bg-green-50 p-3 text-sm text-green-900">{notice}</div>}

      <section className="card space-y-4 p-5" aria-labelledby="budget-heading">
        <div className="flex flex-wrap items-end justify-between gap-4">
          <div>
            <h2 id="budget-heading" className="text-lg font-semibold">Operating budgets</h2>
            <p className="mt-1 max-w-2xl text-sm text-gray-600">
              Build monthly revenue and expense budgets by account. Drafts are editable; approval and locking preserve the approved version.
            </p>
          </div>
          <div className="flex flex-wrap items-end gap-3">
            <label className="text-sm">Budget name
              <input className="input-field mt-1 min-h-11 w-full sm:w-56" value={budgetForm.name}
                onChange={event => setBudgetForm(current => ({ ...current, name: event.target.value }))} />
            </label>
            <label className="text-sm">Fiscal year
              <input className="input-field mt-1 min-h-11 w-28" type="number" min="2000" max="2200"
                value={budgetForm.fiscalYear}
                onChange={event => setBudgetForm(current => ({ ...current, fiscalYear: event.target.value }))} />
            </label>
            <label className="text-sm">Baseline starts
              <input className="input-field mt-1 min-h-11 w-40" type="month" value={budgetForm.baselineFrom}
                onChange={event => setBudgetForm(current => ({ ...current, baselineFrom: event.target.value }))} />
            </label>
            <label className="text-sm">Baseline ends
              <input className="input-field mt-1 min-h-11 w-40" type="month" value={budgetForm.baselineTo}
                onChange={event => setBudgetForm(current => ({ ...current, baselineTo: event.target.value }))} />
            </label>
            <button type="button" className="btn-primary min-h-11" disabled={saving} onClick={() => void createBudget()}>
              Create draft
            </button>
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-3 border-t border-gray-100 pt-3">
          <label className="flex min-h-11 items-center gap-2 text-sm">
            <input type="checkbox" checked={budgetForm.includeProvisional} disabled={!isOwner}
              onChange={event => setBudgetForm(current => ({ ...current, includeProvisional: event.target.checked }))} />
            Include provisional readiness periods
          </label>
          {budgetForm.includeProvisional && (
            <label className="min-w-[min(100%,20rem)] flex-1 text-sm">
              Owner acknowledgement and reason
              <input className="input-field mt-1 min-h-11 w-full" value={budgetForm.acknowledgement}
                onChange={event => setBudgetForm(current => ({ ...current, acknowledgement: event.target.value }))}
                placeholder="Explain why this baseline is acceptable despite its warnings" />
            </label>
          )}
          <p className="text-sm text-gray-600">
            The prior fiscal year is selected by default; every month is checked against its latest readiness evidence.
          </p>
        </div>

        {budgets.length === 0 ? (
          <EmptyState title="No budget versions yet" description="Create a draft to start entering account-level monthly targets." />
        ) : (
          <div className="grid gap-4 lg:grid-cols-[minmax(14rem,0.65fr)_minmax(0,1.35fr)]">
            <label className="text-sm">Budget version
              <select className="input-field mt-1 min-h-11 w-full" value={selectedBudgetId}
                onChange={event => setSelectedBudgetId(event.target.value)}>
                {budgets.map(item => (
                  <option key={item.id} value={item.id}>
                    {item.fiscalYear} · v{item.versionNumber} · {item.name} ({item.status})
                  </option>
                ))}
              </select>
            </label>
            {selectedBudget && (
              <div className="flex flex-wrap items-center gap-2 text-sm">
                <span className="rounded-full bg-slate-100 px-3 py-1 font-medium text-slate-800">{selectedBudget.status}</span>
                <span className="text-gray-600">{selectedBudget.lineCount} budget lines</span>
                <span className={`rounded-full px-3 py-1 font-medium ${
                  selectedBudget.isStale ? 'bg-amber-50 text-amber-900'
                    : selectedBudget.trustStatus === 'Trusted' ? 'bg-green-50 text-green-800'
                      : 'bg-amber-50 text-amber-900'
                }`}>
                  {selectedBudget.isStale ? 'Stale baseline' : `${selectedBudget.trustStatus} baseline`}
                </span>
                <button type="button" className="btn-secondary min-h-11" disabled={saving}
                  onClick={() => void exportBudget()}>Export CSV</button>
                {selectedBudget.status === 'Draft' && (
                  <label className="btn-secondary min-h-11 cursor-pointer">
                    Import CSV
                    <input className="sr-only" type="file" accept=".csv,text/csv"
                      aria-label="Import budget CSV"
                      onChange={event => {
                        const file = event.currentTarget.files?.[0];
                        void importBudget(file);
                        event.currentTarget.value = '';
                      }} />
                  </label>
                )}
                {selectedBudget.status === 'Draft' && (
                  <button type="button" className="btn-secondary min-h-11" disabled={saving}
                    onClick={() => void submitBudget()}>
                    Submit for approval
                  </button>
                )}
                {isOwner && selectedBudget.status === 'PendingApproval' && (
                  <>
                    <label className="sr-only" htmlFor="budget-decision-comment">Approval decision comment</label>
                    <input id="budget-decision-comment" className="input-field min-h-11 min-w-48 flex-1"
                      value={decisionComment} onChange={event => setDecisionComment(event.target.value)}
                      placeholder="Decision comment" />
                    <button type="button" className="btn-primary min-h-11" disabled={saving}
                      onClick={() => void decideBudget(true)}>Approve</button>
                    <button type="button" className="btn-secondary min-h-11" disabled={saving}
                      onClick={() => void decideBudget(false)}>Return to draft</button>
                  </>
                )}
                {isOwner && selectedBudget.status === 'Approved' && (
                  <button type="button" className="btn-primary min-h-11" disabled={saving}
                    onClick={() => void lockBudget()}>Lock version</button>
                )}
              </div>
            )}
          </div>
        )}
        {selectedBudget?.staleReason && (
          <p role="status" className="text-sm text-amber-900">{selectedBudget.staleReason} Re-evaluate the baseline before relying on this version.</p>
        )}

        {selectedBudget?.status === 'Draft' && (
          <div className="grid gap-3 border-t border-gray-100 pt-4 sm:grid-cols-2 xl:grid-cols-4">
            <label className="text-sm">Period
              <input type="month" className="input-field mt-1 min-h-11 w-full" value={lineForm.period}
                onChange={event => setLineForm(current => ({ ...current, period: event.target.value }))} />
            </label>
            <label className="text-sm">Revenue or expense account
              <select className="input-field mt-1 min-h-11 w-full" value={lineForm.accountId}
                onChange={event => setLineForm(current => ({ ...current, accountId: event.target.value }))}>
                <option value="">Select account</option>
                {pnlAccounts.map(account => (
                  <option key={account.id} value={account.id}>{account.code} · {account.name}</option>
                ))}
              </select>
            </label>
            <label className="text-sm">Planning driver
              <select className="input-field mt-1 min-h-11 w-full" value={lineForm.driverType}
                onChange={event => setLineForm(current => ({ ...current, driverType: event.target.value }))}>
                <option value="Manual">Manual amount</option>
                <option value="CoversAverageCheck">Covers × average check</option>
                <option value="OccupancyAverageRate">Occupied rooms × average rate</option>
                <option value="HoursWageRate">Hours × wage rate</option>
              </select>
            </label>
            {lineForm.driverType === 'Manual' ? (
              <label className="text-sm">Budget amount
                <input type="number" min="0" step="0.01" className="input-field mt-1 min-h-11 w-full"
                  value={lineForm.amount} onChange={event => setLineForm(current => ({ ...current, amount: event.target.value }))} />
              </label>
            ) : (
              <>
                <label className="text-sm">
                  {lineForm.driverType === 'CoversAverageCheck' ? 'Covers'
                    : lineForm.driverType === 'HoursWageRate' ? 'Hours' : 'Occupied rooms'}
                  <input type="number" min="0" step="0.01" className="input-field mt-1 min-h-11 w-full"
                    value={lineForm.quantity}
                    onChange={event => setLineForm(current => ({ ...current, quantity: event.target.value }))} />
                </label>
                <label className="text-sm">
                  {lineForm.driverType === 'CoversAverageCheck' ? 'Average check'
                    : lineForm.driverType === 'HoursWageRate' ? 'Wage rate' : 'Average room rate'}
                  <input type="number" min="0" step="0.01" className="input-field mt-1 min-h-11 w-full"
                    value={lineForm.rate}
                    onChange={event => setLineForm(current => ({ ...current, rate: event.target.value }))} />
                </label>
              </>
            )}
            <label className="text-sm sm:col-span-2">Commentary
              <input className="input-field mt-1 min-h-11 w-full" value={lineForm.commentary}
                onChange={event => setLineForm(current => ({ ...current, commentary: event.target.value }))} />
            </label>
            <div className="flex items-end">
              <button type="button" className="btn-secondary min-h-11 w-full sm:w-auto" disabled={saving}
                onClick={() => void saveLine()}>Save budget line</button>
            </div>
          </div>
        )}

        {selectedBudget && (
          <div className="overflow-x-auto border-t border-gray-100 pt-4">
            <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
              <h3 className="font-semibold">Budget versus posted actual</h3>
              {variance && (
                <span className={`text-sm font-medium ${variance.incomeStatementReconciles ? 'text-green-800' : 'text-amber-900'}`}>
                  {variance.incomeStatementReconciles
                    ? 'Actual totals reconcile to the income statement'
                    : 'Actual totals do not fully reconcile to the income statement'}
                </span>
              )}
            </div>
            {variance?.baselineIsStale && (
              <p role="alert" className="mb-3 rounded-md border border-amber-200 bg-amber-50 p-3 text-sm text-amber-950">
                This budget baseline is stale and must be reassessed before it is used. {variance.baselineStaleReason}
              </p>
            )}
            {variance && (
              <>
                <dl className="mb-4 grid gap-3 text-sm sm:grid-cols-2 xl:grid-cols-4">
                  <div><dt className="text-gray-600">Actual revenue</dt><dd className="font-semibold tabular-nums">{formatAmount(variance.actualRevenue)}</dd></div>
                  <div><dt className="text-gray-600">Actual expenses</dt><dd className="font-semibold tabular-nums">{formatAmount(variance.actualExpenses)}</dd></div>
                  <div><dt className="text-gray-600">Actual net income</dt><dd className="font-semibold tabular-nums">{formatAmount(variance.actualNetIncome)}</dd></div>
                  <div><dt className="text-gray-600">Period readiness</dt><dd className="font-semibold">{variance.periodTrust.map(item => item.status).join(', ') || 'No assessed periods'}</dd></div>
                </dl>
                {variance.lines.length === 0 ? (
                  <p className="py-4 text-sm text-gray-600">Add budget lines to see account-level variances.</p>
                ) : (
                  <table className="w-full min-w-[960px] text-left text-sm">
                    <thead className="border-b border-gray-200 text-xs uppercase text-gray-600">
                      <tr><th className="py-2 pr-3">Period</th><th className="py-2 pr-3">Account</th><th className="py-2 pr-3">Budget</th><th className="py-2 pr-3">Actual</th><th className="py-2 pr-3">Variance</th><th className="py-2 pr-3">Assessment</th><th className="py-2">Source drill-down</th></tr>
                    </thead>
                    <tbody className="divide-y divide-gray-100">
                      {variance.lines.map((line, index) => (
                        <tr key={`${line.periodStart}-${line.accountId}-${line.departmentId ?? 'all'}-${index}`}>
                          <td className="py-2 pr-3">{line.periodStart}</td>
                          <td className="py-2 pr-3">{line.accountCode} · {line.accountName}{line.departmentId ? ' · department' : ''}</td>
                          <td className="py-2 pr-3 tabular-nums">{formatAmount(line.budget)}</td>
                          <td className="py-2 pr-3 tabular-nums">{formatAmount(line.actual)}</td>
                          <td className="py-2 pr-3 tabular-nums">{formatAmount(line.variance?.amount)}</td>
                          <td className="py-2 pr-3">{line.variance?.assessment ?? line.actualAttribution}</td>
                          <td className="py-2">
                            {line.sources.length === 0 ? 'No posted source rows' : (
                              <details>
                                <summary className="cursor-pointer font-medium">{line.sources.length} journal source(s)</summary>
                                <ul className="mt-2 space-y-3">
                                  {line.sources.map(source => (
                                    <li key={`${source.journalEntryId}-${source.sourceId ?? 'none'}`} className="rounded-md bg-gray-50 p-3">
                                      <p>{source.journalDate} · {source.sourceType} · {formatAmount(source.amount)}</p>
                                      <p className="break-all text-xs text-gray-600">Journal {source.journalEntryId}{source.sourceId ? ` · Source document ${source.sourceId}` : ''}</p>
                                      <button type="button" className="mt-2 min-h-11 text-sm font-medium text-indigo-700 underline underline-offset-2"
                                        onClick={() => void loadJournal(source.journalEntryId)}>
                                        Load journal lines
                                      </button>
                                      <ul className="mt-2 space-y-1 text-xs">
                                        {journalDetails[source.journalEntryId]?.lines.map(journalLine => (
                                          <li key={journalLine.id}>
                                            {journalLine.accountCode} · {journalLine.accountName} · Dr {formatAmount(journalLine.debit)} / Cr {formatAmount(journalLine.credit)}
                                          </li>
                                        ))}
                                      </ul>
                                    </li>
                                  ))}
                                </ul>
                              </details>
                            )}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                )}
                <div className="mt-4 space-y-2">
                  {variance.periodTrust.map(period => (
                    <details key={period.periodStart} className="rounded-lg border border-gray-200 p-3">
                      <summary className="cursor-pointer text-sm font-medium">
                        {period.periodStart} · {period.status}{period.isStale ? ' · stale' : ''}
                      </summary>
                      <ul className="mt-2 space-y-1 text-sm text-gray-700">
                        {(period.checks ?? []).map(check => (
                          <li key={check.checkKey}><strong>{check.checkKey} — {check.result}:</strong> {check.reason}</li>
                        ))}
                        {period.staleReason && <li>{period.staleReason}</li>}
                      </ul>
                    </details>
                  ))}
                </div>
              </>
            )}
          </div>
        )}
      </section>

      <section className="card space-y-4 p-5" aria-labelledby="scenario-heading">
        <div>
          <h2 id="scenario-heading" className="text-lg font-semibold">Budget scenarios</h2>
          <p className="mt-1 max-w-2xl text-sm text-gray-600">
            Compare transparent price, occupancy, wage and supplier-cost changes against an approved budget. Scenarios do not change the approved version.
          </p>
        </div>
        {selectedBudget?.status === 'Approved' || selectedBudget?.status === 'Locked' ? (
          <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
            <label className="text-sm">Scenario name
              <input className="input-field mt-1 min-h-11 w-full" value={scenarioForm.name}
                onChange={event => setScenarioForm(current => ({ ...current, name: event.target.value }))} />
            </label>
            <label className="text-sm">Revenue price change (%)
              <input className="input-field mt-1 min-h-11 w-full" type="number" min="-100" max="500" step="0.1"
                value={scenarioForm.revenuePriceChangePercent}
                onChange={event => setScenarioForm(current => ({ ...current, revenuePriceChangePercent: event.target.value }))} />
            </label>
            <label className="text-sm">Occupancy change (%)
              <input className="input-field mt-1 min-h-11 w-full" type="number" min="-100" max="500" step="0.1"
                value={scenarioForm.occupancyChangePercent}
                onChange={event => setScenarioForm(current => ({ ...current, occupancyChangePercent: event.target.value }))} />
            </label>
            <label className="text-sm">Wage change (%)
              <input className="input-field mt-1 min-h-11 w-full" type="number" min="-100" max="500" step="0.1"
                value={scenarioForm.wageCostChangePercent}
                onChange={event => setScenarioForm(current => ({ ...current, wageCostChangePercent: event.target.value }))} />
            </label>
            <label className="text-sm">Supplier cost change (%)
              <input className="input-field mt-1 min-h-11 w-full" type="number" min="-100" max="500" step="0.1"
                value={scenarioForm.supplierCostChangePercent}
                onChange={event => setScenarioForm(current => ({ ...current, supplierCostChangePercent: event.target.value }))} />
            </label>
            <label className="text-sm">Wage expense account
              <select className="input-field mt-1 min-h-11 w-full" value={scenarioForm.wageAccountId}
                onChange={event => setScenarioForm(current => ({ ...current, wageAccountId: event.target.value }))}>
                <option value="">Do not apply wage driver</option>
                {pnlAccounts.filter(account => account.accountType === 'Expense')
                  .map(account => <option key={account.id} value={account.id}>{account.code} · {account.name}</option>)}
              </select>
            </label>
            <label className="text-sm">Supplier-cost expense account
              <select className="input-field mt-1 min-h-11 w-full" value={scenarioForm.supplierAccountId}
                onChange={event => setScenarioForm(current => ({ ...current, supplierAccountId: event.target.value }))}>
                <option value="">Do not apply supplier driver</option>
                {pnlAccounts.filter(account => account.accountType === 'Expense')
                  .map(account => <option key={account.id} value={account.id}>{account.code} · {account.name}</option>)}
              </select>
            </label>
            <div className="flex items-end">
              <button type="button" className="btn-primary min-h-11 w-full sm:w-auto" disabled={saving}
                onClick={() => void createScenario()}>Save scenario</button>
            </div>
          </div>
        ) : (
          <p className="rounded-md bg-gray-50 p-3 text-sm text-gray-700">
            Select an approved or locked budget version to create a scenario.
          </p>
        )}
        {scenarios.length === 0 ? (
          <EmptyState title="No scenarios saved" description="A saved scenario compares assumptions with an approved budget without changing it." />
        ) : (
          <div className="divide-y divide-gray-100">
            {scenarios.map(scenario => (
              <details key={scenario.id} className="py-3">
                <summary className="cursor-pointer font-medium">
                  {scenario.name} · approved {formatAmount(scenario.approvedTotal)} · scenario {formatAmount(scenario.scenarioTotal)} · change {formatAmount(scenario.change)}
                </summary>
                <div className="mt-3 overflow-x-auto">
                  <table className="w-full min-w-[600px] text-left text-sm">
                    <thead className="text-xs uppercase text-gray-600">
                      <tr><th className="py-2 pr-3">Period</th><th className="py-2 pr-3">Account</th><th className="py-2 pr-3">Approved</th><th className="py-2 pr-3">Scenario</th><th className="py-2">Change</th></tr>
                    </thead>
                    <tbody className="divide-y divide-gray-100">
                      {scenario.lines.map((line, index) => (
                        <tr key={`${line.periodStart}-${line.accountId}-${index}`}>
                          <td className="py-2 pr-3">{line.periodStart}</td>
                          <td className="py-2 pr-3">{line.accountCode} · {line.accountName}</td>
                          <td className="py-2 pr-3 tabular-nums">{formatAmount(line.approvedBudget)}</td>
                          <td className="py-2 pr-3 tabular-nums">{formatAmount(line.scenarioBudget)}</td>
                          <td className="py-2 tabular-nums">{formatAmount(line.change)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </details>
            ))}
          </div>
        )}
      </section>

      <section className="card space-y-4 p-5" aria-labelledby="labor-heading">
        <div>
          <h2 id="labor-heading" className="text-lg font-semibold">Labor and food-cost analysis</h2>
          <p className="mt-1 max-w-2xl text-sm text-gray-600">
            Labor cost uses posted payroll accrual journals; hours use finalized or paid payroll snapshots. Food-cost results reuse inventory valuation, POS theoretical COGS and stock movements.
          </p>
        </div>
        <div className="flex flex-wrap items-end gap-3">
          <label className="text-sm">From
            <input className="input-field mt-1 min-h-11 w-full" type="date" value={analysisRange.from}
              onChange={event => setAnalysisRange(current => ({ ...current, from: event.target.value }))} />
          </label>
          <label className="text-sm">To
            <input className="input-field mt-1 min-h-11 w-full" type="date" value={analysisRange.to}
              onChange={event => setAnalysisRange(current => ({ ...current, to: event.target.value }))} />
          </label>
          <button type="button" className="btn-secondary min-h-11" disabled={saving}
            onClick={() => void loadLaborAndCogs()}>Load reports</button>
        </div>
        {labor && (
          <div className="overflow-x-auto">
            <h3 className="mb-2 font-semibold">Payroll and labor indicators</h3>
            <p className="mb-3 text-sm text-gray-600">
              {labor.from} to {labor.to}. Payroll hours use complete finalized/paid runs; the cost numerator uses only posted payroll-expense journals.
              {labor.unallocatedPayrollExpense !== 0 && ` Payroll expense not assigned to a venue: ${formatAmount(labor.unallocatedPayrollExpense)}.`}
            </p>
            <table className="w-full min-w-[680px] text-left text-sm">
              <thead className="text-xs uppercase text-gray-600">
                <tr><th className="py-2 pr-3">Measure</th><th className="py-2">Actual</th></tr>
              </thead>
              <tbody className="divide-y divide-gray-100">
                <tr><th className="py-2 pr-3 font-medium">Posted payroll expense</th><td className="py-2 tabular-nums">{formatAmount(labor.postedPayrollExpense)}</td></tr>
                <tr><th className="py-2 pr-3 font-medium">Revenue</th><td className="py-2 tabular-nums">{formatAmount(labor.revenue)}</td></tr>
                <tr><th className="py-2 pr-3 font-medium">Labor cost / revenue</th><td className="py-2 tabular-nums">{labor.laborCostPercentOfRevenue == null ? 'Not available' : `${labor.laborCostPercentOfRevenue}%`}</td></tr>
                <tr><th className="py-2 pr-3 font-medium">Payroll hours / overtime</th><td className="py-2 tabular-nums">{formatAmount(labor.payrollHours)} / {formatAmount(labor.payrollOvertimeHours)}</td></tr>
                <tr><th className="py-2 pr-3 font-medium">Scheduled hours / payroll variance</th><td className="py-2 tabular-nums">{formatAmount(labor.scheduledHours)} / {formatAmount(labor.hoursVariance)}</td></tr>
                <tr><th className="py-2 pr-3 font-medium">Cost per cover / occupied room-night</th><td className="py-2 tabular-nums">{formatAmount(labor.costPerCover)} / {formatAmount(labor.costPerOccupiedRoomNight)}</td></tr>
              </tbody>
            </table>
          </div>
        )}
        {cogs && (
          <div className="overflow-x-auto border-t border-gray-100 pt-4">
            <h3 className="mb-2 font-semibold">Food and beverage actual versus theoretical</h3>
            <p className="mb-3 text-sm text-gray-600">
              Formula COGS is opening stock + receipts − closing stock. Usage variance excludes recorded waste and stocktake adjustments. Purchase price variance is (receipt unit cost − prior effective standard cost) × received quantity; receipts without prior cost history are reported as unavailable.
            </p>
            <table className="w-full min-w-[940px] text-left text-sm">
              <thead className="text-xs uppercase text-gray-600">
                <tr><th className="py-2 pr-3">Category</th><th className="py-2 pr-3">Formula actual</th><th className="py-2 pr-3">POS theoretical</th><th className="py-2 pr-3">Unrecorded usage variance</th><th className="py-2 pr-3">Purchase price variance</th><th className="py-2 pr-3">Receipts without standard cost</th><th className="py-2">Ledger variance</th></tr>
              </thead>
              <tbody className="divide-y divide-gray-100">
                {cogs.categories.map(row => (
                  <tr key={row.category}>
                    <th className="py-2 pr-3 font-medium">{row.category}</th>
                    <td className="py-2 pr-3 tabular-nums">{formatAmount(row.formulaCogs)}</td>
                    <td className="py-2 pr-3 tabular-nums">{formatAmount(row.theoreticalPosCogs)}</td>
                    <td className="py-2 pr-3 tabular-nums">{formatAmount(row.unrecordedUsageVariance)}</td>
                    <td className="py-2 pr-3 tabular-nums">{row.purchasePriceVariance == null ? 'No prior standard' : formatAmount(row.purchasePriceVariance)}</td>
                    <td className="py-2 pr-3 tabular-nums">{row.priceVarianceUnpricedReceipts}</td>
                    <td className="py-2 tabular-nums">{formatAmount(cogs.totals.varianceToLedger)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
            <h4 className="mt-4 font-medium">Recent supplier price movements (10% threshold)</h4>
            {priceAlerts.length === 0 ? (
              <p className="mt-2 text-sm text-gray-600">No price movements crossed the threshold.</p>
            ) : (
              <ul className="mt-2 space-y-1 text-sm">
                {priceAlerts.map(alert => (
                  <li key={alert.id}>{alert.name}: {formatAmount(alert.previousUnitCost)} → {formatAmount(alert.latestUnitCost)} ({alert.changePercent}%)</li>
                ))}
              </ul>
            )}
          </div>
        )}
      </section>

      <section className="card space-y-4 p-5" aria-labelledby="forecast-heading">
        <div>
          <h2 id="forecast-heading" className="text-lg font-semibold">Transparent monthly forecasts</h2>
          <p className="mt-1 max-w-2xl text-sm text-gray-600">
            Moving-average forecasts use posted ledger actuals. Each baseline period is checked against its current readiness assessment before it is included.
          </p>
        </div>
        <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <label className="text-sm">Forecast name
            <input className="input-field mt-1 min-h-11 w-full" value={forecastForm.name}
              onChange={event => setForecastForm(current => ({ ...current, name: event.target.value }))} />
          </label>
          <label className="text-sm">Method
            <select className="input-field mt-1 min-h-11 w-full" value={forecastForm.method}
              onChange={event => setForecastForm(current => ({
                ...current,
                method: event.target.value,
                measure: event.target.value === 'BookingPace' &&
                  current.measure !== 'Occupancy' && current.measure !== 'Covers' ? 'Covers' : current.measure,
              }))}>
              <option value="MovingAverage">Moving average</option>
              <option value="SeasonalTrend">Seasonal trend</option>
              <option value="BookingPace">Booking pace</option>
            </select>
          </label>
          <label className="text-sm">Measure
            <select className="input-field mt-1 min-h-11 w-full" value={forecastForm.measure}
              onChange={event => setForecastForm(current => ({ ...current, measure: event.target.value }))}>
              <option value="Revenue" disabled={forecastForm.method === 'BookingPace'}>Revenue</option>
              <option value="Expense" disabled={forecastForm.method === 'BookingPace'}>Expense</option>
              <option value="Account" disabled={forecastForm.method === 'BookingPace'}>One account</option>
              <option value="Occupancy">Occupancy</option><option value="Covers">Covers</option>
              <option value="Purchasing">Purchasing (receipts)</option><option value="CashFlow">Cash flow</option>
            </select>
          </label>
          {forecastForm.measure === 'Account' && (
            <label className="text-sm">Account
              <select className="input-field mt-1 min-h-11 w-full" value={forecastForm.accountId}
                onChange={event => setForecastForm(current => ({ ...current, accountId: event.target.value }))}>
                <option value="">Select account</option>
                {pnlAccounts.map(account => <option key={account.id} value={account.id}>{account.code} · {account.name}</option>)}
              </select>
            </label>
          )}
          <label className="text-sm">Baseline starts
            <input type="month" className="input-field mt-1 min-h-11 w-full" value={forecastForm.dataFrom}
              onChange={event => setForecastForm(current => ({ ...current, dataFrom: event.target.value }))} />
          </label>
          <label className="text-sm">Baseline ends
            <input type="month" className="input-field mt-1 min-h-11 w-full" value={forecastForm.dataTo}
              onChange={event => setForecastForm(current => ({ ...current, dataTo: event.target.value }))} />
          </label>
          <label className="text-sm">Moving-average window (months)
            <input type="number" min="2" max="24" className="input-field mt-1 min-h-11 w-full"
              disabled={forecastForm.method !== 'MovingAverage'}
              value={forecastForm.windowSize}
              onChange={event => setForecastForm(current => ({ ...current, windowSize: event.target.value }))} />
          </label>
          <label className="text-sm">Forecast horizon (months)
            <input type="number" min="1" max="36" className="input-field mt-1 min-h-11 w-full"
              value={forecastForm.horizon}
              onChange={event => setForecastForm(current => ({ ...current, horizon: event.target.value }))} />
          </label>
          <label className="flex min-h-11 items-center gap-2 self-end text-sm">
            <input type="checkbox" checked={forecastForm.includeProvisional}
              disabled={!isOwner}
              onChange={event => setForecastForm(current => ({ ...current, includeProvisional: event.target.checked }))} />
            Include provisional periods
          </label>
          {forecastForm.includeProvisional && (
            <label className="text-sm sm:col-span-2 xl:col-span-3">Authorized acknowledgement and reason
              <input className="input-field mt-1 min-h-11 w-full" value={forecastForm.acknowledgement}
                onChange={event => setForecastForm(current => ({ ...current, acknowledgement: event.target.value }))}
                placeholder="Explain why this baseline is acceptable despite its readiness warnings" />
            </label>
          )}
        </div>
        {!isOwner && <p className="text-sm text-amber-900">Only an Owner can explicitly include provisional or stale periods.</p>}
        <p className="text-sm text-gray-600">
          Seasonal trend requires 24 consecutive months; booking pace requires 3 months and is available for occupancy or covers only. Each method reports its actual data window and backtest coverage.
        </p>
        <button type="button" className="btn-primary min-h-11" disabled={saving} onClick={() => void createForecast()}>
          Create forecast
        </button>

        <div className="overflow-x-auto border-t border-gray-100 pt-4">
          <h3 className="mb-3 font-semibold">Saved forecasts</h3>
          <div className="mb-4 grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
            <label className="text-sm">Reforecast actuals through
              <input className="input-field mt-1 min-h-11 w-full" type="month" value={reforecastThrough}
                onChange={event => setReforecastThrough(event.target.value)} />
            </label>
            <label className="text-sm">Remaining forecast horizon (months)
              <input className="input-field mt-1 min-h-11 w-full" type="number" min="1" max="36"
                value={reforecastHorizon} onChange={event => setReforecastHorizon(event.target.value)} />
            </label>
            <label className="flex min-h-11 items-center gap-2 self-end text-sm">
              <input type="checkbox" checked={includeProvisionalReforecast} disabled={!isOwner}
                onChange={event => setIncludeProvisionalReforecast(event.target.checked)} />
              Include provisional periods
            </label>
            {includeProvisionalReforecast && (
              <label className="text-sm sm:col-span-2 xl:col-span-4">Owner acknowledgement and reason
                <input className="input-field mt-1 min-h-11 w-full" value={reforecastReason}
                  onChange={event => setReforecastReason(event.target.value)}
                  placeholder="Explain why the rolling baseline is acceptable despite its readiness warnings" />
              </label>
            )}
          </div>
          {reforecastResult && (
            <section className="mb-4 rounded-md border border-gray-200 p-3" aria-label="Latest rolling reforecast">
              <h4 className="font-semibold">Latest rolling reforecast: {reforecastResult.forecast.name}</h4>
              <p className="mt-1 text-sm text-gray-600">
                Actuals are shown through the selected period; the saved forecast covers the remaining horizon.
              </p>
              <div className="mt-3 overflow-x-auto">
                <table className="w-full min-w-[620px] text-left text-sm">
                  <thead className="text-xs uppercase text-gray-600">
                    <tr><th className="py-1 pr-3">Period</th><th className="py-1 pr-3">Type</th><th className="py-1 pr-3">Value</th><th className="py-1 pr-3">Lower range</th><th className="py-1">Upper range</th></tr>
                  </thead>
                  <tbody>
                    {[...reforecastResult.actualsToDate, ...reforecastResult.forecast.points]
                      .sort((left, right) => left.periodStart.localeCompare(right.periodStart))
                      .map(point => (
                        <tr key={`${point.periodStart}-${point.backtestActual == null ? 'forecast' : 'actual'}`}>
                          <td className="py-1 pr-3">{point.periodStart}</td>
                          <td className="py-1 pr-3">{point.backtestActual == null ? 'Forecast' : 'Actual'}</td>
                          <td className="py-1 pr-3 tabular-nums">{formatAmount(point.backtestActual ?? point.estimate)}</td>
                          <td className="py-1 pr-3 tabular-nums">{formatAmount(point.lowerBound)}</td>
                          <td className="py-1 tabular-nums">{formatAmount(point.upperBound)}</td>
                        </tr>
                      ))}
                  </tbody>
                </table>
              </div>
            </section>
          )}
          {forecasts.length === 0 ? (
            <EmptyState title="No forecasts saved" description="Choose a trusted baseline window and create a forecast to see its method and backtest." />
          ) : (
            <div className="space-y-4">
              {forecasts.map(forecast => (
                <article key={forecast.id} className="border-b border-gray-100 pb-4 last:border-0">
                  <div className="flex flex-wrap items-start justify-between gap-3">
                    <div>
                      <h4 className="font-semibold">{forecast.name}</h4>
                      <p className="text-sm text-gray-600">
                        {forecast.measure} · {forecast.method} · {forecast.dataFrom} to {forecast.dataTo} · {forecast.methodDetails.dataWindowMonths} monthly observations
                      </p>
                      <p className="text-sm text-gray-600">{forecast.methodDetails.sourceDefinition}</p>
                    </div>
                    <span className={`rounded-full px-3 py-1 text-sm font-medium ${forecast.isStale ? 'bg-amber-50 text-amber-900' : 'bg-green-50 text-green-800'}`}>
                      {forecast.isStale ? 'Stale baseline' : 'Baseline current'}
                    </span>
                  </div>
                  {forecast.staleReason && <p className="mt-2 text-sm text-amber-900">{forecast.staleReason}</p>}
                  <p className="mt-2 text-sm text-gray-700">
                    Range: {forecast.methodDetails.rangeMethod}. Backtest MAPE: {forecast.accuracy.mapePercent == null ? 'not available' : `${forecast.accuracy.mapePercent}%`}
                    {' '}({forecast.accuracy.scoredPeriods} scored; {forecast.accuracy.excludedZeroActualPeriods} zero-actual periods excluded).
                  </p>
                  <button type="button" className="btn-secondary mt-3 min-h-11" disabled={saving}
                    onClick={() => void createReforecast(forecast)}>
                    Create rolling reforecast
                  </button>
                  <div className="mt-3 overflow-x-auto">
                    <table className="w-full min-w-[720px] text-left text-sm">
                      <thead className="text-xs uppercase text-gray-600">
                        <tr><th className="py-1 pr-3">Month</th><th className="py-1 pr-3">Type</th><th className="py-1 pr-3">Estimate</th><th className="py-1 pr-3">Actual</th><th className="py-1 pr-3">Lower range</th><th className="py-1">Upper range</th></tr>
                      </thead>
                      <tbody>
                        {forecast.points.map(point => (
                          <tr key={point.periodStart}>
                            <td className="py-1 pr-3">{point.periodStart}</td>
                            <td className="py-1 pr-3">{point.backtestActual == null ? 'Forecast' : 'Backtest'}</td>
                            <td className="py-1 pr-3 tabular-nums">{formatAmount(point.estimate)}</td>
                            <td className="py-1 pr-3 tabular-nums">{point.backtestActual == null ? 'n/a' : formatAmount(point.backtestActual)}</td>
                            <td className="py-1 pr-3 tabular-nums">{formatAmount(point.lowerBound)}</td>
                            <td className="py-1 tabular-nums">{formatAmount(point.upperBound)}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                  <details className="mt-3">
                    <summary className="cursor-pointer text-sm font-medium">Baseline trust evidence</summary>
                    <ul className="mt-2 space-y-2 text-sm">
                      {forecast.dataTrust.map(period => (
                        <li key={period.periodStart} className="rounded-md bg-gray-50 p-3">
                          <strong>{period.periodStart} · {period.status}</strong>
                          {period.staleReason && <p>{period.staleReason}</p>}
                          <ul className="mt-1 text-gray-700">
                            {(period.checks ?? []).map(check => (
                              <li key={check.checkKey}>{check.checkKey}: {check.result} — {check.reason}</li>
                            ))}
                          </ul>
                        </li>
                      ))}
                    </ul>
                  </details>
                </article>
              ))}
            </div>
          )}
        </div>
      </section>
    </section>
  );
}
