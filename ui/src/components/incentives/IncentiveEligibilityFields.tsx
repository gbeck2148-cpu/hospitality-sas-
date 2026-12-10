import { useEffect } from 'react';
import { useApi } from '../../hooks/useApi';
import { useEntitlements } from '../../hooks/useEntitlements';
import { incentiveEligibilitiesApi, type IncentiveEligibilityDto } from '../../lib/services';

type Selection = Pick<IncentiveEligibilityDto, 'promotionIds' | 'loyaltyProgramIds' | 'acceptGiftCards'>;

export function IncentiveEligibilityFields({
  venueId,
  targetType,
  targetId,
  value,
  onChange,
}: {
  venueId?: string;
  targetType: IncentiveEligibilityDto['targetType'];
  targetId?: string;
  value: Selection;
  onChange: (value: Selection) => void;
}) {
  const { hasModule, loading: entitlementsLoading } = useEntitlements();
  const available = !entitlementsLoading && hasModule('crm_loyalty_giftcards');
  const { data: options, loading, error } = useApi(
    () => incentiveEligibilitiesApi.options(venueId),
    [venueId],
    available,
  );

  useEffect(() => {
    if (!available || !targetId) return;
    let active = true;
    void incentiveEligibilitiesApi.get(targetType, targetId).then(result => {
      if (active) onChange({
        promotionIds: result.promotionIds,
        loyaltyProgramIds: result.loyaltyProgramIds,
        acceptGiftCards: result.acceptGiftCards,
      });
    }).catch(() => {
      // Keep the draft selections usable if the existing settings cannot load.
    });
    return () => { active = false; };
  }, [available, targetId, targetType]);

  if (!available) return null;
  const toggle = (ids: string[], id: string) => ids.includes(id)
    ? ids.filter(current => current !== id)
    : [...ids, id];

  return (
    <fieldset className="rounded-lg border border-gray-200 p-4 space-y-3">
      <legend className="px-1 text-sm font-semibold text-gray-900">Eligible offers and rewards</legend>
      <p className="text-xs text-gray-600">Choose which tenant offers can be used with this item or package. Gift cards are selected at checkout.</p>
      {loading ? <p className="text-sm text-gray-500">Loading tenant offers…</p> : error ? (
        <p role="alert" className="text-sm text-red-700">Could not load promotions and loyalty programs: {error}</p>
      ) : (
        <div className="grid gap-4 sm:grid-cols-2">
          <div>
            <p className="mb-2 text-xs font-medium uppercase tracking-wide text-gray-500">Promotions</p>
            {(options?.promotions ?? []).length === 0 ? <p className="text-sm text-gray-500">No active promotions for this tenant.</p> :
              <div className="space-y-2">{options?.promotions.map(item => (
                <label key={item.id} className="flex items-start gap-2 text-sm text-gray-800">
                  <input type="checkbox" checked={value.promotionIds.includes(item.id)}
                    onChange={() => onChange({ ...value, promotionIds: toggle(value.promotionIds, item.id) })} />
                  <span><span className="font-medium">{item.name}</span>{item.details && <span className="block text-xs text-gray-500">{item.details}</span>}</span>
                </label>
              ))}</div>}
          </div>
          <div>
            <p className="mb-2 text-xs font-medium uppercase tracking-wide text-gray-500">Loyalty rewards</p>
            {(options?.loyaltyPrograms ?? []).length === 0 ? <p className="text-sm text-gray-500">No active loyalty programs for this tenant.</p> :
              <div className="space-y-2">{options?.loyaltyPrograms.map(item => (
                <label key={item.id} className="flex items-start gap-2 text-sm text-gray-800">
                  <input type="checkbox" checked={value.loyaltyProgramIds.includes(item.id)}
                    onChange={() => onChange({ ...value, loyaltyProgramIds: toggle(value.loyaltyProgramIds, item.id) })} />
                  <span><span className="font-medium">{item.name}</span>{item.details && <span className="block text-xs text-gray-500">{item.details} reward</span>}</span>
                </label>
              ))}</div>}
          </div>
        </div>
      )}
      <label className="flex items-center gap-2 text-sm text-gray-800">
        <input type="checkbox" checked={value.acceptGiftCards}
          onChange={event => onChange({ ...value, acceptGiftCards: event.target.checked })} />
        Allow gift cards at checkout
      </label>
    </fieldset>
  );
}
