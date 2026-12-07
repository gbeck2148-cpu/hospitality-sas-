import { confirmAction } from '../../components/shared';
import { useState } from 'react';
import { ordersApi } from '../../lib/services';
import type { OrderDetail, OrderSplitDto } from '../../lib/services';
import { useApi } from '../../hooks/useApi';
import { ErrorBanner, LoadingSpinner } from '../../components/shared';

type SplitMode = 'list' | 'even' | 'itemized';

export interface DraftOrderLine {
  id: string;
  itemName: string;
  quantity: number;
}

export interface DraftOrderSplitPlan {
  mode: 'even' | 'itemized';
  count: number;
  labels: string[];
  allocations: Record<string, number[]>;
}

function distributeDraftLines(lines: DraftOrderLine[], count: number) {
  const allocations: Record<string, number[]> = {};
  for (const line of lines) {
    const each = Math.floor(line.quantity / count);
    const remainder = line.quantity % count;
    allocations[line.id] = Array.from({ length: count }, (_, index) => each + (index < remainder ? 1 : 0));
  }
  return allocations;
}

export function createDraftOrderSplitPlan(
  mode: DraftOrderSplitPlan['mode'],
  lines: DraftOrderLine[],
  count = 2,
): DraftOrderSplitPlan {
  const splitCount = Math.min(8, Math.max(2, Math.floor(count)));
  return {
    mode,
    count: splitCount,
    labels: Array.from({ length: splitCount }, (_, index) => `Check ${index + 1}`),
    allocations: distributeDraftLines(lines, splitCount),
  };
}

export function isDraftItemizedSplitPlanValid(plan: DraftOrderSplitPlan, lines: DraftOrderLine[]) {
  return lines.length > 0
    && lines.every(line => {
      const allocations = plan.allocations[line.id] ?? [];
      return allocations.length === plan.count
        && allocations.every(quantity => Number.isInteger(quantity) && quantity >= 0 && quantity <= line.quantity)
        && allocations.reduce((total, quantity) => total + quantity, 0) === line.quantity;
    })
    && Array.from({ length: plan.count }, (_, index) =>
      lines.some(line => (plan.allocations[line.id]?.[index] ?? 0) > 0)
    ).every(Boolean)
    && plan.labels.length === plan.count
    && plan.labels.every(label => label.trim().length > 0);
}

export function OrderSplitPlanBuilder({
  lines,
  plan,
  onChange,
}: {
  lines: DraftOrderLine[];
  plan: DraftOrderSplitPlan | null;
  onChange: (plan: DraftOrderSplitPlan | null) => void;
}) {
  const setMode = (mode: DraftOrderSplitPlan['mode']) => {
    onChange(createDraftOrderSplitPlan(mode, lines, plan?.count ?? 2));
  };
  const updateCount = (value: number) => {
    const count = Math.min(8, Math.max(2, Math.floor(value || 2)));
    const next = createDraftOrderSplitPlan(plan?.mode ?? 'even', lines, count);
    next.labels = Array.from({ length: count }, (_, index) => plan?.labels[index] || `Check ${index + 1}`);
    onChange(next);
  };
  const updateAllocation = (lineId: string, splitIndex: number, quantity: number) => {
    if (!plan) return;
    const base = plan.allocations[lineId] ?? Array.from({ length: plan.count }, () => 0);
    onChange({
      ...plan,
      allocations: {
        ...plan.allocations,
        [lineId]: base.map((value, index) => index === splitIndex
          ? Math.min(lines.find(line => line.id === lineId)?.quantity ?? 0, Math.max(0, Math.floor(quantity || 0)))
          : value),
      },
    });
  };
  const valid = plan?.mode === 'itemized' && isDraftItemizedSplitPlanValid(plan, lines);

  return (
    <section className="space-y-3 border-t border-[#d8ded5] pt-5">
      <div>
        <h3 className="text-base font-semibold text-[#173c32]">Plan the checks</h3>
        <p className="mt-1 text-sm text-[#52645c]">Choose how the saved order will be divided before collection.</p>
      </div>
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          aria-pressed={plan === null}
          className={`rounded-md border px-3 py-2 text-sm font-medium ${plan === null ? 'border-[#173c32] bg-[#173c32] text-[#fffdf5]' : 'border-[#c9d2c8] bg-white text-[#173c32]'}`}
          onClick={() => onChange(null)}
        >
          No split
        </button>
        <button
          type="button"
          aria-pressed={plan?.mode === 'even'}
          className={`rounded-md border px-3 py-2 text-sm font-medium ${plan?.mode === 'even' ? 'border-[#173c32] bg-[#173c32] text-[#fffdf5]' : 'border-[#c9d2c8] bg-white text-[#173c32]'}`}
          onClick={() => setMode('even')}
        >
          Split evenly
        </button>
        <button
          type="button"
          aria-pressed={plan?.mode === 'itemized'}
          className={`rounded-md border px-3 py-2 text-sm font-medium ${plan?.mode === 'itemized' ? 'border-[#173c32] bg-[#173c32] text-[#fffdf5]' : 'border-[#c9d2c8] bg-white text-[#173c32]'}`}
          onClick={() => setMode('itemized')}
        >
          Split by items
        </button>
      </div>

      {plan && (
        <div className="space-y-4 rounded-lg border border-[#d8ded5] bg-[#f7f5eb] p-4">
          <div className="flex flex-wrap items-end gap-3">
            <label className="block text-sm font-medium text-[#233c33]">
              Number of checks
              <input
                type="number"
                min={2}
                max={8}
                step={1}
                value={plan.count}
                onChange={event => updateCount(Number(event.target.value))}
                className="input-field mt-1 w-32"
              />
            </label>
            {plan.mode === 'even' && (
              <p className="pb-2 text-sm text-[#52645c]">Even checks use the final saved total, including any applied adjustment and tip.</p>
            )}
          </div>

          {plan.mode === 'itemized' && (
            <div className="space-y-3">
              <div className="grid gap-3 sm:grid-cols-2">
                {plan.labels.map((label, index) => (
                  <label key={index} className="block text-sm font-medium text-[#233c33]">
                    Check {index + 1} label
                    <input
                      className="input-field mt-1"
                      maxLength={80}
                      value={label}
                      onChange={event => onChange({
                        ...plan,
                        labels: plan.labels.map((item, currentIndex) => currentIndex === index ? event.target.value : item),
                      })}
                    />
                  </label>
                ))}
              </div>
              <div className="overflow-x-auto rounded-md border border-[#d8ded5] bg-white">
                <table className="min-w-full text-left text-sm">
                  <thead className="bg-[#e9ede5] text-xs uppercase text-[#40564a]">
                    <tr>
                      <th className="px-3 py-2">Item</th>
                      <th className="px-3 py-2">Qty</th>
                      {plan.labels.map((label, index) => <th key={index} className="px-3 py-2">{label || `Check ${index + 1}`}</th>)}
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-[#e7e9e2]">
                    {lines.map(line => (
                      <tr key={line.id}>
                        <td className="px-3 py-2 font-medium text-[#233c33]">{line.itemName}</td>
                        <td className="px-3 py-2 tabular-nums text-[#52645c]">{line.quantity}</td>
                        {plan.labels.map((_, index) => (
                          <td key={index} className="px-3 py-2">
                            <input
                              aria-label={`${line.itemName} quantity for ${plan.labels[index] || `Check ${index + 1}`}`}
                              type="number"
                              min={0}
                              max={line.quantity}
                              step={1}
                              value={plan.allocations[line.id]?.[index] ?? 0}
                              onChange={event => updateAllocation(line.id, index, Number(event.target.value))}
                              className="input-field w-20"
                            />
                          </td>
                        ))}
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              {!valid && (
                <p role="alert" className="text-sm text-[#8b3d2c]">
                  Assign each item unit exactly once and give every check a label and at least one item.
                </p>
              )}
            </div>
          )}
        </div>
      )}
    </section>
  );
}

function distributeLines(lines: OrderDetail['lines'], count: number) {
  const allocations: Record<string, number[]> = {};
  for (const line of lines.filter(item => !item.isVoided)) {
    const each = Math.floor(line.quantity / count);
    const remainder = line.quantity % count;
    allocations[line.id] = Array.from({ length: count }, (_, index) => each + (index < remainder ? 1 : 0));
  }
  return allocations;
}

export function OrderSplitsPanel({ order, currencyCode }: { order: OrderDetail; currencyCode: string }) {
  const { data: splits, loading, error, refresh } = useApi(() => ordersApi.listSplits(order.id), [order.id]);
  const [mode, setMode] = useState<SplitMode>('list');
  const [splitCount, setSplitCount] = useState(2);
  const [labels, setLabels] = useState(['Check 1', 'Check 2']);
  const [allocations, setAllocations] = useState(() => distributeLines(order.lines, 2));
  const [busy, setBusy] = useState(false);
  const [actionError, setActionError] = useState('');
  const [message, setMessage] = useState('');
  const formatMoney = (amount: number) =>
    new Intl.NumberFormat(undefined, { style: 'currency', currency: currencyCode }).format(amount);

  const activeLines = order.lines.filter(line => !line.isVoided);
  const validItemizedSplit = activeLines.length > 0
    && activeLines.every(line => {
      const lineAllocations = allocations[line.id] ?? [];
      return lineAllocations.length === splitCount
        && lineAllocations.every(quantity => Number.isInteger(quantity) && quantity >= 0 && quantity <= line.quantity)
        && lineAllocations.reduce((total, quantity) => total + quantity, 0) === line.quantity;
    })
    && Array.from({ length: splitCount }, (_, index) =>
      activeLines.some(line => (allocations[line.id]?.[index] ?? 0) > 0)
    ).every(Boolean)
    && labels.length === splitCount
    && labels.every(label => label.trim().length > 0);

  const updateSplitCount = (value: number) => {
    const nextCount = Math.min(8, Math.max(2, Math.floor(value || 2)));
    setSplitCount(nextCount);
    setLabels(current => Array.from({ length: nextCount }, (_, index) => current[index] || `Check ${index + 1}`));
    setAllocations(distributeLines(order.lines, nextCount));
  };

  const createSplits = async () => {
    if (splits?.length && splits.some(split => split.paymentStatus !== 'Unpaid')) {
      setActionError('A paid or refunded check exists. Its split plan cannot be replaced.');
      return;
    }
    if (splits?.length && !await confirmAction('Replace the existing unpaid split plan?')) return;

    setBusy(true);
    setActionError('');
    setMessage('');
    try {
      if (mode === 'even') {
        await ordersApi.createEvenSplits(order.id, splitCount);
      } else {
        await ordersApi.createItemizedSplits(order.id, labels.map((label, index) => ({
          label: label.trim(),
          lineAllocations: activeLines
            .map(line => ({ orderLineItemId: line.id, quantity: allocations[line.id]?.[index] ?? 0 }))
            .filter(allocation => allocation.quantity > 0),
        })));
      }
      setMode('list');
      setMessage('Bill splits created.');
      await refresh();
    } catch (err) {
      setActionError(err instanceof Error ? err.message : 'Could not create bill splits.');
    } finally {
      setBusy(false);
    }
  };

  const updateAllocation = (lineId: string, splitIndex: number, value: number) => {
    setAllocations(current => ({
      ...current,
      [lineId]: (current[lineId] ?? Array.from({ length: splitCount }, () => 0))
        .map((quantity, index) => index === splitIndex
          ? Math.min(activeLines.find(line => line.id === lineId)?.quantity ?? 0, Math.max(0, Math.floor(value || 0)))
          : quantity),
    }));
  };

  if (loading) return <LoadingSpinner message="Loading bill splits..." />;
  if (error) return <ErrorBanner error={error} onRetry={refresh} />;

  return (
    <section className="space-y-3 border-t border-gray-200 pt-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h4 className="font-semibold text-gray-900">Bill splitting</h4>
          <p className="text-xs text-gray-500">Create an even split or assign every active item quantity to a named check.</p>
        </div>
        {mode === 'list' && (
          <div className="flex gap-2">
            <button type="button" className="btn-secondary text-sm" onClick={() => setMode('even')}>Split evenly</button>
            <button type="button" className="btn-secondary text-sm" onClick={() => { setAllocations(distributeLines(order.lines, splitCount)); setMode('itemized'); }}>Split by items</button>
          </div>
        )}
      </div>

      {message && <p role="status" className="rounded-sm bg-green-50 p-2 text-sm text-green-800">{message}</p>}
      {actionError && <p role="alert" className="rounded-sm bg-red-50 p-2 text-sm text-red-700">{actionError}</p>}

      {mode === 'list' && (!splits?.length ? (
        <p className="rounded-lg bg-gray-50 p-3 text-sm text-gray-500">No split checks have been created for this order.</p>
      ) : (
        <div className="overflow-x-auto rounded-lg border border-gray-200">
          <table className="min-w-full text-left text-sm">
            <thead className="bg-gray-50 text-xs uppercase text-gray-500"><tr><th className="px-3 py-2">Check</th><th className="px-3 py-2">Subtotal</th><th className="px-3 py-2">Tax</th><th className="px-3 py-2">Tip</th><th className="px-3 py-2">Total</th><th className="px-3 py-2">Payment status</th></tr></thead>
            <tbody className="divide-y divide-gray-100">
              {splits.map((split: OrderSplitDto) => (
                <tr key={split.id}>
                  <td className="px-3 py-2 font-medium">{split.label}</td>
                  <td className="px-3 py-2">{formatMoney(split.subtotal)}</td>
                  <td className="px-3 py-2">{formatMoney(split.tax)}</td>
                  <td className="px-3 py-2">{formatMoney(split.tipAmount)}</td>
                  <td className="px-3 py-2 font-semibold">{formatMoney(split.total)}</td>
                  <td className="px-3 py-2">{split.paymentStatus}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ))}

      {mode !== 'list' && (
        <div className="rounded-lg border border-gray-200 bg-gray-50 p-4">
          <div className="flex flex-wrap items-end gap-3">
            <label className="text-sm font-medium text-gray-700">
              Number of checks
              <input type="number" min={2} max={8} step={1} value={splitCount} onChange={event => updateSplitCount(Number(event.target.value))} className="input-field mt-1 w-32" />
            </label>
            {mode === 'even' && <p className="pb-2 text-xs text-gray-500">Remainder cents are assigned to the first checks.</p>}
          </div>

          {mode === 'itemized' && (
            <div className="mt-4 space-y-3">
              {labels.map((label, index) => (
                <label key={index} className="block text-sm font-medium text-gray-700">
                  Check {index + 1} label
                  <input className="input-field mt-1" maxLength={80} value={label} onChange={event => setLabels(current => current.map((item, currentIndex) => currentIndex === index ? event.target.value : item))} />
                </label>
              ))}
              <div className="overflow-x-auto rounded-sm border border-gray-200 bg-white">
                <table className="min-w-full text-left text-sm">
                  <thead className="bg-gray-50 text-xs uppercase text-gray-500"><tr><th className="px-3 py-2">Item</th><th className="px-3 py-2">Order qty</th>{labels.map((label, index) => <th key={index} className="px-3 py-2">{label || `Check ${index + 1}`}</th>)}</tr></thead>
                  <tbody className="divide-y divide-gray-100">
                    {activeLines.map(line => {
                      const allocated = (allocations[line.id] ?? []).reduce((total, quantity) => total + quantity, 0);
                      return (
                        <tr key={line.id}>
                          <td className="px-3 py-2">{line.menuItemNameSnapshot}<span className="ml-1 text-xs text-gray-500">({allocated}/{line.quantity} assigned)</span></td>
                          <td className="px-3 py-2">{line.quantity}</td>
                          {labels.map((_, index) => (
                            <td key={index} className="px-3 py-2">
                              <input aria-label={`${line.menuItemNameSnapshot} quantity for ${labels[index] || `Check ${index + 1}`}`} type="number" min={0} max={line.quantity} step={1} value={allocations[line.id]?.[index] ?? 0} onChange={event => updateAllocation(line.id, index, Number(event.target.value))} className="input-field w-20" />
                            </td>
                          ))}
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
              {!validItemizedSplit && <p className="text-sm text-amber-700">Assign every active item unit exactly once and give each check a label and at least one item.</p>}
            </div>
          )}

          <div className="mt-4 flex justify-end gap-2">
            <button type="button" className="btn-secondary" disabled={busy} onClick={() => setMode('list')}>Cancel</button>
            <button type="button" className="btn-primary" disabled={busy || (mode === 'itemized' && !validItemizedSplit)} onClick={() => void createSplits()}>{busy ? 'Creating…' : 'Create split checks'}</button>
          </div>
          <p className="mt-3 text-xs text-gray-500">Split-check payment processing is not available in this workflow yet; use these checks to track bill allocation.</p>
        </div>
      )}
    </section>
  );
}
