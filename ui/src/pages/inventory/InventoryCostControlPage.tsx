import { useState } from 'react';
import { Link } from 'react-router-dom';
import { ErrorBanner, LoadingSpinner, VenueSelector } from '../../components/shared';
import { useApi } from '../../hooks/useApi';
import { useAuth } from '../../hooks/useAuth';
import { useEntitlements } from '../../hooks/useEntitlements';
import {
  inventoryApi as inventoryCostControlApi,
  menuItemsApi,
  type InventoryItemDto,
  type MenuItemDto,
  type PagedResponse,
} from '../../lib/services';

type WorkflowTab = 'recipes' | 'transfers' | 'waste';
type RecipeIngredientDraft = {
  kind: 'inventory' | 'prep';
  itemId: string;
  quantity: string;
  unitCode: string;
  yieldFactor: string;
  trimFactor: string;
};
type WasteLineDraft = { itemId: string; lotId: string; quantity: string };
type TransferLineDraft = { itemId: string; lotId: string; quantity: string };

export function InventoryCostControlPage() {
  const { user } = useAuth();
  const { hasModule } = useEntitlements();
  const [venueId, setVenueId] = useState('');
  const [tab, setTab] = useState<WorkflowTab>('recipes');
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [successMessage, setSuccessMessage] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const isManager = user?.role === 'Owner' || user?.role === 'Manager';

  const menuItems = useApi(
    () => venueId ? menuItemsApi.list({ venueId }) : Promise.resolve([] as MenuItemDto[]),
    [venueId],
  );
  const inventoryItems = useApi<PagedResponse<InventoryItemDto>>(
    () => inventoryCostControlApi.list({ venueId, pageSize: 100 }),
    [venueId],
    !!venueId,
  );
  const locations = useApi(
    () => venueId ? inventoryCostControlApi.listLocations(venueId) : Promise.resolve([]),
    [venueId],
  );
  const allLocations = useApi(
    () => venueId ? inventoryCostControlApi.listLocations() : Promise.resolve([]),
    [venueId],
  );
  const prepItems = useApi(
    () => venueId ? inventoryCostControlApi.listPrepItems(venueId) : Promise.resolve([]),
    [venueId],
  );
  const transfers = useApi(
    () => venueId ? inventoryCostControlApi.listTransfers(venueId) : Promise.resolve([]),
    [venueId],
  );
  const waste = useApi(
    () => venueId ? inventoryCostControlApi.listWaste(venueId) : Promise.resolve([]),
    [venueId],
  );
  const [recipeOwnerType, setRecipeOwnerType] = useState<'menu' | 'prep'>('menu');
  const [recipeOwnerId, setRecipeOwnerId] = useState('');
  const [yieldQuantity, setYieldQuantity] = useState('1');
  const [portionQuantity, setPortionQuantity] = useState('1');
  const [allergens, setAllergens] = useState('');
  const [ingredients, setIngredients] = useState<RecipeIngredientDraft[]>([
    { kind: 'inventory', itemId: '', quantity: '1', unitCode: '', yieldFactor: '1', trimFactor: '1' },
  ]);
  const [recipeVersions, setRecipeVersions] = useState<Record<string, any[]>>({});
  const [recipeCosts, setRecipeCosts] = useState<Record<string, number>>({});
  const [prepName, setPrepName] = useState('');
  const [prepUnit, setPrepUnit] = useState('Each');

  const [wasteLocationId, setWasteLocationId] = useState('');
  const [wasteLines, setWasteLines] = useState<WasteLineDraft[]>([
    { itemId: '', lotId: '', quantity: '1' },
  ]);
  const [wasteReason, setWasteReason] = useState('');
  const [wasteNotes, setWasteNotes] = useState('');
  const [wastePhotoUrl, setWastePhotoUrl] = useState('');

  const [transferSourceId, setTransferSourceId] = useState('');
  const [transferDestinationId, setTransferDestinationId] = useState('');
  const [transferLines, setTransferLines] = useState<TransferLineDraft[]>([
    { itemId: '', lotId: '', quantity: '1' },
  ]);
  const [transferNotes, setTransferNotes] = useState('');
  const [priceItemId, setPriceItemId] = useState('');
  const [proposedPrice, setProposedPrice] = useState('');
  const [priceImpact, setPriceImpact] = useState<any | null>(null);
  const transferSource = (allLocations.data ?? []).find(location => location.id === transferSourceId);
  const transferItems = useApi<PagedResponse<InventoryItemDto>>(
    () => inventoryCostControlApi.list({ venueId: transferSource?.venueId, pageSize: 100 }),
    [transferSource?.venueId],
    !!transferSource,
  );

  const items = inventoryItems.data?.items ?? [];
  const runAction = async (action: () => Promise<unknown>, success: string, refresh?: () => void) => {
    setBusy(true);
    setErrorMessage(null);
    setSuccessMessage(null);
    try {
      await action();
      refresh?.();
      setSuccessMessage(success);
    } catch (error) {
      setErrorMessage(error instanceof Error ? error.message : 'The action could not be completed.');
    } finally {
      setBusy(false);
    }
  };

  const loadRecipe = async (ownerId: string, ownerType: 'menu' | 'prep') => {
    if (!ownerId) return;
    setErrorMessage(null);
    try {
      const versions = await inventoryCostControlApi.listRecipes(
        ownerType === 'menu' ? ownerId : undefined,
        ownerType === 'prep' ? ownerId : undefined,
      );
      setRecipeVersions(current => ({ ...current, [ownerId]: versions }));
    } catch (error) {
      setErrorMessage(error instanceof Error ? error.message : 'Recipe versions could not be loaded.');
    }
  };

  const addIngredient = () => setIngredients(current => [
    ...current,
    { kind: 'inventory', itemId: '', quantity: '1', unitCode: '', yieldFactor: '1', trimFactor: '1' },
  ]);

  if (!isManager) {
    return (
      <div className="card p-6">
        <h1 className="text-xl font-semibold">Cost-control workflows</h1>
        <p className="mt-2 text-sm text-gray-600" role="alert">This area is available to owners and managers only.</p>
        <Link className="mt-4 inline-block text-brand-700 underline" to="/inventory">Return to inventory</Link>
      </div>
    );
  }
  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center gap-3">
        <h1 className="text-xl font-semibold text-gray-900">Cost-control workflows</h1>
        <label className="text-sm font-medium text-gray-700">Venue:</label>
        <VenueSelector value={venueId} onChange={setVenueId} />
        <Link to="/inventory" className="ml-auto text-sm text-brand-700 underline">Inventory and reports</Link>
      </div>
      {errorMessage && <div role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700">{errorMessage}</div>}
      {successMessage && <div role="status" className="rounded-lg bg-green-50 p-3 text-sm text-green-700">{successMessage}</div>}
      {!venueId ? <div className="card p-5 text-sm text-gray-600">Select a venue to manage recipes, transfers, and waste approvals.</div> : (
        <section className="card p-4 sm:p-5">
          {menuItems.loading || inventoryItems.loading || prepItems.loading
            ? <LoadingSpinner message="Loading cost-control data..." />
            : null}
          {menuItems.error && <ErrorBanner error={menuItems.error} onRetry={menuItems.refresh} />}
          {inventoryItems.error && <ErrorBanner error={inventoryItems.error} onRetry={inventoryItems.refresh} />}
          {prepItems.error && <ErrorBanner error={prepItems.error} onRetry={prepItems.refresh} />}
          {allLocations.error && <ErrorBanner error={allLocations.error} onRetry={allLocations.refresh} />}
          <div className="mb-5 flex flex-wrap gap-2 border-b pb-3" role="tablist" aria-label="Inventory cost-control workflows">
            {(['recipes', 'transfers', 'waste'] as const).map(value => (
              <button key={value} role="tab" aria-selected={tab === value} onClick={() => setTab(value)}
                className={`rounded-md px-3 py-2 text-sm capitalize ${tab === value ? 'bg-brand-50 text-brand-700' : 'text-gray-600 hover:bg-gray-50'}`}>
                {value}
              </button>
            ))}
          </div>

          {tab === 'recipes' && (
            <div className="space-y-6">
              <div>
                <h2 className="font-semibold">New recipe version</h2>
                <p className="mt-1 text-sm text-gray-500">Each save publishes a dated version; ingredient and prep-item lines support nested recipes.</p>
                <div className="mt-3 grid gap-3 sm:grid-cols-2">
                  <label className="text-sm">Recipe owner type
                    <select className="input-field mt-1" value={recipeOwnerType} onChange={event => { setRecipeOwnerType(event.target.value as 'menu' | 'prep'); setRecipeOwnerId(''); }}>
                      <option value="menu">Menu item</option><option value="prep">Prep item</option>
                    </select>
                  </label>
                  <label className="text-sm">Owner
                    <select className="input-field mt-1" value={recipeOwnerId} onChange={event => setRecipeOwnerId(event.target.value)}>
                      <option value="">Select owner</option>
                      {(recipeOwnerType === 'menu' ? menuItems.data ?? [] : prepItems.data ?? []).map(owner => (
                        <option key={owner.id} value={owner.id}>{owner.name}</option>
                      ))}
                    </select>
                  </label>
                  <label className="text-sm">Yield quantity<input className="input-field mt-1" type="number" min="0.0001" step="any" value={yieldQuantity} onChange={event => setYieldQuantity(event.target.value)} /></label>
                  <label className="text-sm">Portion quantity<input className="input-field mt-1" type="number" min="0.0001" step="any" value={portionQuantity} onChange={event => setPortionQuantity(event.target.value)} /></label>
                  <label className="text-sm sm:col-span-2">Allergens (comma separated)<input className="input-field mt-1" value={allergens} onChange={event => setAllergens(event.target.value)} /></label>
                </div>
                <div className="mt-4 space-y-3">
                  {ingredients.map((line, index) => {
                    const selectedItem = items.find((item: InventoryItemDto) => item.id === line.itemId);
                    const selectedPrep = (prepItems.data ?? []).find(item => item.id === line.itemId);
                    return (
                      <div key={index} className="grid gap-2 rounded-lg border p-3 sm:grid-cols-6">
                        <label className="text-xs">Ingredient type<select className="input-field mt-1" value={line.kind} onChange={event => setIngredients(current => current.map((entry, i) => i === index ? { ...entry, kind: event.target.value as 'inventory' | 'prep', itemId: '', unitCode: '' } : entry))}><option value="inventory">Inventory</option><option value="prep">Prep item</option></select></label>
                        <label className="text-xs sm:col-span-2">Ingredient<select className="input-field mt-1" value={line.itemId} onChange={event => {
                          const itemId = event.target.value;
                          const item = line.kind === 'inventory' ? items.find((candidate: InventoryItemDto) => candidate.id === itemId) : (prepItems.data ?? []).find(candidate => candidate.id === itemId);
                          setIngredients(current => current.map((entry, i) => i === index ? { ...entry, itemId, unitCode: line.kind === 'inventory' ? (item as InventoryItemDto | undefined)?.unit ?? '' : (item as { outputUnitCode: string } | undefined)?.outputUnitCode ?? '' } : entry));
                        }}><option value="">Select ingredient</option>{(line.kind === 'inventory' ? items : prepItems.data ?? []).map(item => <option key={item.id} value={item.id}>{item.name}</option>)}</select></label>
                        <label className="text-xs">Quantity<input className="input-field mt-1" type="number" min="0.0001" step="any" value={line.quantity} onChange={event => setIngredients(current => current.map((entry, i) => i === index ? { ...entry, quantity: event.target.value } : entry))} /></label>
                        <label className="text-xs">Unit<input className="input-field mt-1" value={line.unitCode || selectedItem?.unit || selectedPrep?.outputUnitCode || ''} onChange={event => setIngredients(current => current.map((entry, i) => i === index ? { ...entry, unitCode: event.target.value } : entry))} /></label>
                        <div className="grid grid-cols-2 gap-2">
                          <label className="text-xs">Yield<input className="input-field mt-1" type="number" min="0.0001" max="1" step="any" value={line.yieldFactor} onChange={event => setIngredients(current => current.map((entry, i) => i === index ? { ...entry, yieldFactor: event.target.value } : entry))} /></label>
                          <label className="text-xs">Trim<input className="input-field mt-1" type="number" min="0.0001" max="1" step="any" value={line.trimFactor} onChange={event => setIngredients(current => current.map((entry, i) => i === index ? { ...entry, trimFactor: event.target.value } : entry))} /></label>
                        </div>
                        {ingredients.length > 1 && <button type="button" className="text-xs text-red-700 sm:col-span-6 sm:text-left" onClick={() => setIngredients(current => current.filter((_, i) => i !== index))}>Remove ingredient</button>}
                      </div>
                    );
                  })}
                  <button type="button" className="btn-secondary" onClick={addIngredient}>Add ingredient</button>
                </div>
                <div className="mt-4 flex flex-wrap gap-2">
                  <button type="button" disabled={busy || !recipeOwnerId || ingredients.some(line => !line.itemId || Number(line.quantity) <= 0)} className="btn-primary" onClick={() => runAction(async () => {
                    await inventoryCostControlApi.createRecipe({
                      ...(recipeOwnerType === 'menu' ? { menuItemId: recipeOwnerId } : { prepItemId: recipeOwnerId }),
                      effectiveFrom: new Date().toISOString(),
                      yieldQuantity: Number(yieldQuantity),
                      portionQuantity: Number(portionQuantity),
                      allergens: allergens.split(',').map(value => value.trim()).filter(Boolean),
                      ingredients: ingredients.map(line => ({
                        ...(line.kind === 'inventory' ? { inventoryItemId: line.itemId } : { prepItemId: line.itemId }),
                        quantity: Number(line.quantity), unitCode: line.unitCode,
                        yieldFactor: Number(line.yieldFactor), trimFactor: Number(line.trimFactor),
                      })),
                    });
                    await loadRecipe(recipeOwnerId, recipeOwnerType);
                  }, 'Recipe version created.')}>Create version</button>
                  {recipeOwnerType === 'prep' && <button type="button" disabled={busy || !venueId || !prepName.trim()} className="btn-secondary" onClick={() => runAction(async () => {
                    await inventoryCostControlApi.createPrepItem({ venueId, name: prepName.trim(), outputUnitCode: prepUnit });
                    setPrepName('');
                    await prepItems.refresh();
                  }, 'Prep item created.')}>Create prep item</button>}
                </div>
                {recipeOwnerType === 'prep' && <div className="mt-3 grid gap-2 sm:grid-cols-2"><input className="input-field" aria-label="New prep item name" value={prepName} onChange={event => setPrepName(event.target.value)} placeholder="New prep item name" /><input className="input-field" aria-label="Prep output unit" value={prepUnit} onChange={event => setPrepUnit(event.target.value)} /></div>}
              </div>
              <div className="border-t pt-4">
                <div className="flex flex-wrap items-end gap-2">
                  <label className="text-sm">Menu item cost
                    <select className="input-field mt-1" value={priceItemId} onChange={event => setPriceItemId(event.target.value)}><option value="">Select menu item</option>{(menuItems.data ?? []).map(item => <option key={item.id} value={item.id}>{item.name}</option>)}</select>
                  </label>
                  <button disabled={busy || !priceItemId} className="btn-secondary" onClick={() => runAction(async () => {
                    const result = await inventoryCostControlApi.recalculateRecipeCost(priceItemId);
                    setRecipeCosts(current => ({ ...current, [priceItemId]: result.costPerPortion }));
                  }, 'Recipe cost recalculated.')}>Recalculate cost</button>
                  <label className="text-sm">New price<input className="input-field mt-1" type="number" min="0" step="0.01" value={proposedPrice} onChange={event => setProposedPrice(event.target.value)} /></label>
                  <button disabled={busy || !venueId || !priceItemId || !proposedPrice || Number(proposedPrice) < 0} className="btn-secondary" onClick={() => runAction(async () => {
                    const impact = await inventoryCostControlApi.getMenuPriceImpact(venueId, priceItemId, Number(proposedPrice));
                    setPriceImpact(impact);
                  }, 'Price impact calculated.')}>Preview impact</button>
                  {hasModule('menu_catalog') && <button disabled={busy || !priceItemId || !proposedPrice || Number(proposedPrice) < 0} className="btn-primary" onClick={() => runAction(async () => {
                    await inventoryCostControlApi.applyMenuPrice(priceItemId, Number(proposedPrice), crypto.randomUUID());
                    await menuItems.refresh();
                    setPriceImpact(null);
                  }, 'Menu price updated.')}>Apply price</button>}
                </div>
                {priceImpact && <p className="mt-2 text-sm text-gray-700">
                  Projected contribution change over 28 days: {priceImpact.contributionChange?.toLocaleString() ?? 'Unavailable'} ·
                  Proposed margin: {priceImpact.proposedContributionMargin?.toLocaleString() ?? 'Unavailable'}
                </p>}
                {priceItemId && recipeCosts[priceItemId] !== undefined &&                 <p className="mt-2 text-sm text-gray-700">
                  Current recipe cost per portion: {recipeCosts[priceItemId].toLocaleString()}
                  {menuItems.data?.find(item => item.id === priceItemId) &&
                    ` · Contribution margin: ${(menuItems.data.find(item => item.id === priceItemId)!.price - recipeCosts[priceItemId]).toLocaleString()}`}
                </p>}
                <div className="mt-4">
                  <button disabled={!recipeOwnerId || busy} className="btn-secondary" onClick={() => void loadRecipe(recipeOwnerId, recipeOwnerType)}>Load selected owner versions</button>
                  {(recipeVersions[recipeOwnerId] ?? []).map(version => (
                    <div className="mt-2 rounded border p-3 text-sm" key={version.id}>
                      <div className="flex flex-wrap justify-between gap-2"><strong>Version {version.versionNumber}</strong><span>Effective {new Date(version.effectiveFrom).toLocaleDateString()}</span></div>
                      <p className="mt-1 text-gray-600">Yield {version.yieldQuantity} · Portion {version.portionQuantity} · {version.ingredients?.length ?? 0} ingredients</p>
                      {!!version.ingredients?.length && <ul className="mt-1 list-inside list-disc text-xs text-gray-600">
                        {version.ingredients.map((ingredient: any) => <li key={ingredient.id}>{ingredient.quantity} {ingredient.unitCode} · {ingredient.inventoryItemId ? 'inventory ingredient' : 'prep item'}</li>)}
                      </ul>}
                      {!!version.allergens?.length && <p className="text-xs text-amber-800">Allergens: {version.allergens.join(', ')}</p>}
                    </div>
                  ))}
                </div>
              </div>
            </div>
          )}

          {tab === 'transfers' && (
            <div className="space-y-5">
              <div>
                <h2 className="font-semibold">Request a stock transfer</h2>
                {locations.loading ? <LoadingSpinner message="Loading locations..." /> : locations.error ? <ErrorBanner error={locations.error} onRetry={locations.refresh} /> : null}
                <div className="mt-3 grid gap-3 sm:grid-cols-2">
                  <label className="text-sm">From<select className="input-field mt-1" value={transferSourceId} onChange={event => { setTransferSourceId(event.target.value); setTransferLines(current => current.map(line => ({ ...line, itemId: '' }))); }}><option value="">Select location</option>{(allLocations.data ?? []).map(location => <option key={location.id} value={location.id}>{location.name}</option>)}</select></label>
                  <label className="text-sm">To<select className="input-field mt-1" value={transferDestinationId} onChange={event => setTransferDestinationId(event.target.value)}><option value="">Select location</option>{(allLocations.data ?? []).map(location => <option key={location.id} value={location.id}>{location.name}</option>)}</select></label>
                  <label className="text-sm sm:col-span-2">Notes<input className="input-field mt-1" value={transferNotes} onChange={event => setTransferNotes(event.target.value)} /></label>
                </div>
                <div className="mt-3 space-y-2">
                  {transferLines.map((line, index) => (
                    <div key={index} className="grid gap-2 rounded border p-3 sm:grid-cols-[2fr_1fr_1fr_auto]">
                      <label className="text-xs">Item<select className="input-field mt-1" value={line.itemId} onChange={event => setTransferLines(current => current.map((entry, i) => i === index ? { ...entry, itemId: event.target.value } : entry))}><option value="">Select item</option>{(transferItems.data?.items ?? []).map((item: InventoryItemDto) => <option key={item.id} value={item.id}>{item.name}</option>)}</select></label>
                      <label className="text-xs">Quantity<input className="input-field mt-1" type="number" min="0.0001" step="any" value={line.quantity} onChange={event => setTransferLines(current => current.map((entry, i) => i === index ? { ...entry, quantity: event.target.value } : entry))} /></label>
                      <label className="text-xs">Lot ID (optional)<input className="input-field mt-1" value={line.lotId} onChange={event => setTransferLines(current => current.map((entry, i) => i === index ? { ...entry, lotId: event.target.value } : entry))} /></label>
                      {transferLines.length > 1 && <button type="button" className="self-end text-xs text-red-700" onClick={() => setTransferLines(current => current.filter((_, i) => i !== index))}>Remove</button>}
                    </div>
                  ))}
                  <button type="button" className="btn-secondary" onClick={() => setTransferLines(current => [...current, { itemId: '', lotId: '', quantity: '1' }])}>Add line</button>
                </div>
                <button className="btn-primary mt-3" disabled={busy || !transferSourceId || !transferDestinationId || transferSourceId === transferDestinationId || transferLines.some(line => !line.itemId || Number(line.quantity) <= 0)}
                  onClick={() => runAction(async () => {
                    await inventoryCostControlApi.createTransfer({
                      sourceLocationId: transferSourceId,
                      destinationLocationId: transferDestinationId,
                      notes: transferNotes || undefined,
                      lines: transferLines.map(line => ({ inventoryItemId: line.itemId, quantity: Number(line.quantity), lotId: line.lotId || undefined })),
                    }, crypto.randomUUID());
                    await transfers.refresh();
                  }, 'Transfer requested.')}>Request transfer</button>
              </div>
              <div className="space-y-2 border-t pt-4">
                <h2 className="font-semibold">Transfer lifecycle</h2>
                {transfers.loading ? <LoadingSpinner message="Loading transfers..." /> : transfers.error ? <ErrorBanner error={transfers.error} onRetry={transfers.refresh} /> : (transfers.data ?? []).length === 0 ? <p className="text-sm text-gray-500">No transfers for this venue.</p> : (transfers.data ?? []).map((transfer: any) => (
                  <div key={transfer.id} className="flex flex-wrap items-center justify-between gap-3 rounded border p-3">
                    <div><p className="text-sm font-medium">{transfer.status} · {transfer.lines?.length ?? 0} lines</p><p className="text-xs text-gray-500">{transfer.notes || transfer.id}</p></div>
                    <div className="flex gap-2">
                      {transfer.status === 'Requested' && <button className="btn-secondary" disabled={busy} onClick={() => runAction(() => inventoryCostControlApi.dispatchTransfer(transfer.id), 'Transfer dispatched.', transfers.refresh)}>Dispatch</button>}
                      {transfer.status === 'InTransit' && <button className="btn-primary" disabled={busy} onClick={() => runAction(() => inventoryCostControlApi.receiveTransfer(transfer.id, (transfer.lines ?? []).map((line: any) => ({ inventoryTransferLineId: line.id, receivedQuantity: line.dispatchedQuantity ?? line.requestedQuantity }))), 'Transfer received.', transfers.refresh)}>Receive requested quantities</button>}
                      {transfer.status === 'Received' && <button className="btn-secondary" disabled={busy} onClick={() => {
                        const reason = window.prompt('Reversal reason');
                        if (!reason?.trim()) return;
                        void runAction(() => inventoryCostControlApi.reverseTransfer(transfer.id, reason.trim(), crypto.randomUUID()), 'Transfer reversed.', transfers.refresh);
                      }}>Reverse</button>}
                    </div>
                  </div>
                ))}
              </div>
            </div>
          )}

          {tab === 'waste' && (
            <div className="space-y-5">
              <div>
                <h2 className="font-semibold">Record waste or expiry</h2>
                <div className="mt-3 grid gap-3 sm:grid-cols-2">
                  <label className="text-sm">Location<select className="input-field mt-1" value={wasteLocationId} onChange={event => setWasteLocationId(event.target.value)}><option value="">Select location</option>{(locations.data ?? []).map(location => <option key={location.id} value={location.id}>{location.name}</option>)}</select></label>
                  <label className="text-sm">Reason code<input className="input-field mt-1" value={wasteReason} onChange={event => setWasteReason(event.target.value)} placeholder="Waste, expiry, spoilage" /></label>
                  <label className="text-sm sm:col-span-2">Notes<input className="input-field mt-1" value={wasteNotes} onChange={event => setWasteNotes(event.target.value)} /></label>
                  <label className="text-sm sm:col-span-2">Photo URL (optional)<input className="input-field mt-1" type="url" value={wastePhotoUrl} onChange={event => setWastePhotoUrl(event.target.value)} /></label>
                </div>
                <div className="mt-3 space-y-2">
                  {wasteLines.map((line, index) => (
                    <div key={index} className="grid gap-2 rounded border p-3 sm:grid-cols-[2fr_1fr_1fr_auto]">
                      <label className="text-xs">Item<select className="input-field mt-1" value={line.itemId} onChange={event => setWasteLines(current => current.map((entry, i) => i === index ? { ...entry, itemId: event.target.value } : entry))}><option value="">Select item</option>{items.map((item: InventoryItemDto) => <option key={item.id} value={item.id}>{item.name}</option>)}</select></label>
                      <label className="text-xs">Quantity<input className="input-field mt-1" type="number" min="0.0001" step="any" value={line.quantity} onChange={event => setWasteLines(current => current.map((entry, i) => i === index ? { ...entry, quantity: event.target.value } : entry))} /></label>
                      <label className="text-xs">Lot ID (optional)<input className="input-field mt-1" value={line.lotId} onChange={event => setWasteLines(current => current.map((entry, i) => i === index ? { ...entry, lotId: event.target.value } : entry))} /></label>
                      {wasteLines.length > 1 && <button type="button" className="self-end text-xs text-red-700" onClick={() => setWasteLines(current => current.filter((_, i) => i !== index))}>Remove</button>}
                    </div>
                  ))}
                  <button type="button" className="btn-secondary" onClick={() => setWasteLines(current => [...current, { itemId: '', lotId: '', quantity: '1' }])}>Add line</button>
                </div>
                <button className="btn-primary mt-3" disabled={busy || !wasteLocationId || wasteLines.some(line => !line.itemId || Number(line.quantity) <= 0) || !wasteReason.trim()}
                  onClick={() => runAction(async () => {
                    await inventoryCostControlApi.createWaste({
                      locationId: wasteLocationId,
                      reasonCode: wasteReason.trim(),
                      notes: wasteNotes || undefined,
                      photoUrl: wastePhotoUrl || undefined,
                      lines: wasteLines.map(line => ({ inventoryItemId: line.itemId, quantity: Number(line.quantity), lotId: line.lotId || undefined })),
                    }, crypto.randomUUID());
                    await waste.refresh();
                  }, 'Waste document created.')}>Create waste document</button>
              </div>
              <div className="space-y-2 border-t pt-4">
                <h2 className="font-semibold">Approval queue and history</h2>
                {waste.loading ? <LoadingSpinner message="Loading waste documents..." /> : waste.error ? <ErrorBanner error={waste.error} onRetry={waste.refresh} /> : (waste.data ?? []).length === 0 ? <p className="text-sm text-gray-500">No waste documents for this venue.</p> : (waste.data ?? []).map((document: any) => (
                  <div key={document.id} className="flex flex-wrap items-center justify-between gap-3 rounded border p-3">
                    <div><p className="text-sm font-medium">{document.reasonCode} · {document.status}</p><p className="text-xs text-gray-500">{document.notes || new Date(document.createdAt).toLocaleString()}</p></div>
                    <div className="flex gap-2">
                      {document.status === 'Draft' && <button className="btn-secondary" disabled={busy} onClick={() => runAction(() => inventoryCostControlApi.submitWaste(document.id), 'Waste submitted for approval.', waste.refresh)}>Submit</button>}
                      {document.status === 'PendingApproval' && <>
                        <button className="btn-primary" disabled={busy} onClick={() => runAction(() => inventoryCostControlApi.approveWaste(document.id), 'Waste approved and posted.', waste.refresh)}>Approve and post</button>
                        <button className="btn-secondary" disabled={busy} onClick={() => runAction(() => inventoryCostControlApi.rejectWaste(document.id), 'Waste rejected.', waste.refresh)}>Reject</button>
                      </>}
                      {document.status === 'Posted' && <button className="btn-secondary" disabled={busy} onClick={() => {
                        const reason = window.prompt('Reversal reason');
                        if (!reason?.trim()) return;
                        void runAction(() => inventoryCostControlApi.reverseWaste(document.id, reason.trim(), crypto.randomUUID()), 'Waste reversed.', waste.refresh);
                      }}>Reverse</button>}
                    </div>
                  </div>
                ))}
              </div>
            </div>
          )}
        </section>
      )}
    </div>
  );
}
