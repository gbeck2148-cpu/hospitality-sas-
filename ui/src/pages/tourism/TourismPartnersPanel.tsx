import { useState, type FormEvent } from 'react';
import { Link } from 'react-router-dom';
import { Building2, Plus, Save, UsersRound, X } from 'lucide-react';
import { EmptyState, ErrorBanner, LoadingSpinner } from '../../components/shared';
import { useApi } from '../../hooks/useApi';
import { useMyPermissions } from '../../hooks/useMyPermissions';
import { tourismApi, type TourismPartnerDto } from '../../lib/services';

type PartnerDraft = {
  supplierId: string;
  name: string;
  contactEmail: string;
  contactPhone: string;
  commissionPercentage: string;
  mayViewNetRates: boolean;
  isActive: boolean;
  userAccountIds: string[];
};

const emptyDraft: PartnerDraft = {
  supplierId: '',
  name: '',
  contactEmail: '',
  contactPhone: '',
  commissionPercentage: '0',
  mayViewNetRates: false,
  isActive: true,
  userAccountIds: [],
};

export function TourismPartnersPanel() {
  const { canAccessAction } = useMyPermissions();
  const canList = canAccessAction('Tourism', 'ListPartners');
  const canSave = canAccessAction('Tourism', 'SavePartner', 'POST');
  const partners = useApi(tourismApi.partners, [], canList);
  const users = useApi(tourismApi.partnerUsers, [], canList || canSave);
  const suppliers = useApi(tourismApi.partnerSuppliers, [], canSave);
  const [formOpen, setFormOpen] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [draft, setDraft] = useState<PartnerDraft>(emptyDraft);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  if (!canList && !canSave) return null;

  const startCreate = () => {
    setEditingId(null);
    setFormOpen(true);
    setDraft({ ...emptyDraft, supplierId: suppliers.data?.[0]?.id ?? '' });
    setError(null);
    setMessage(null);
  };

  const startEdit = (partner: TourismPartnerDto) => {
    setEditingId(partner.id);
    setFormOpen(true);
    setDraft({
      supplierId: partner.supplierId ?? '',
      name: partner.name,
      contactEmail: partner.contactEmail ?? '',
      contactPhone: partner.contactPhone ?? '',
      commissionPercentage: String(partner.commissionPercentage),
      mayViewNetRates: partner.mayViewNetRates,
      isActive: partner.isActive,
      userAccountIds: partner.userAccountIds,
    });
    setError(null);
    setMessage(null);
  };

  const closeForm = () => {
    setEditingId(null);
    setFormOpen(false);
    setDraft(emptyDraft);
    setError(null);
  };

  const toggleUser = (userId: string, checked: boolean) => {
    setDraft(current => ({
      ...current,
      userAccountIds: checked
        ? [...new Set([...current.userAccountIds, userId])]
        : current.userAccountIds.filter(id => id !== userId),
    }));
  };

  const save = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);
    setMessage(null);
    const commissionPercentage = Number(draft.commissionPercentage);
    if (!draft.supplierId || !draft.name.trim()) {
      setError('Select a supplier and enter a partner name.');
      return;
    }
    if (!Number.isFinite(commissionPercentage) || commissionPercentage < 0 || commissionPercentage > 100) {
      setError('Commission must be between 0 and 100 percent.');
      return;
    }

    setSaving(true);
    try {
      await tourismApi.savePartner({
        id: editingId,
        supplierId: draft.supplierId,
        name: draft.name.trim(),
        contactEmail: draft.contactEmail.trim() || null,
        contactPhone: draft.contactPhone.trim() || null,
        commissionPercentage,
        mayViewNetRates: draft.mayViewNetRates,
        isActive: draft.isActive,
        userAccountIds: draft.isActive ? draft.userAccountIds : [],
      });
      setMessage(editingId ? 'Partner details and portal access updated.' : 'Tourism partner created.');
      closeForm();
      await Promise.all([partners.refresh(), users.refresh()]);
    } catch (reason: unknown) {
      setError(reason instanceof Error ? reason.message : 'Tourism partner could not be saved.');
    } finally {
      setSaving(false);
    }
  };

  const eligibleUsers = (users.data ?? []).filter(user =>
    !user.partnerId || user.partnerId === editingId);

  return (
    <section className="card space-y-4 p-5" aria-labelledby="tourism-partners-title">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 id="tourism-partners-title" className="flex items-center gap-2 font-semibold text-gray-950">
            <Building2 size={18} aria-hidden="true" /> Tourism partners
          </h2>
          <p className="mt-1 text-sm text-gray-600">Link external partner login accounts to the partner they represent.</p>
        </div>
        {canSave && !formOpen && (
          <button type="button" onClick={startCreate} className="control-button-primary flex items-center gap-2">
            <Plus size={16} aria-hidden="true" /> Add partner
          </button>
        )}
      </header>

      {error && <ErrorBanner error={error} />}
      {message && <p role="status" className="rounded-lg bg-green-50 px-3 py-2 text-sm text-green-800">{message}</p>}
      {partners.error && <ErrorBanner error={partners.error} onRetry={() => void partners.refresh()} />}
      {users.error && <ErrorBanner error={users.error} onRetry={() => void users.refresh()} />}
      {partners.loading && <LoadingSpinner />}

      {!partners.loading && canList && partners.data?.length === 0 && !formOpen && (
        <EmptyState title="No tourism partners yet" description="Add a partner, then assign an active Tourism External Partner user account." />
      )}

      {canList && !!partners.data?.length && (
        <div className="divide-y divide-gray-100 rounded-lg border border-gray-200">
          {partners.data.map(partner => {
            const assignedEmails = (users.data ?? [])
              .filter(user => user.partnerId === partner.id)
              .map(user => user.email);
            return (
              <article key={partner.id} className="flex flex-wrap items-center justify-between gap-3 p-4">
                <div>
                  <div className="flex flex-wrap items-center gap-2">
                    <h3 className="font-medium text-gray-900">{partner.name}</h3>
                    <span className={partner.isActive ? 'badge bg-green-100 text-green-800' : 'badge bg-gray-100 text-gray-700'}>
                      {partner.isActive ? 'Active' : 'Inactive'}
                    </span>
                  </div>
                  <p className="mt-1 text-sm text-gray-600">
                    {suppliers.data?.find(supplier => supplier.id === partner.supplierId)?.name ?? 'Supplier'}
                    {' · '}{partner.commissionPercentage}% commission
                  </p>
                  <p className="mt-1 flex items-center gap-1 text-xs text-gray-500">
                    <UsersRound size={13} aria-hidden="true" />
                    {partner.activeUsers} linked portal {partner.activeUsers === 1 ? 'user' : 'users'}
                    {assignedEmails.length > 0 ? ` · ${assignedEmails.join(', ')}` : ''}
                  </p>
                </div>
                {canSave && (
                  <button type="button" onClick={() => startEdit(partner)} className="control-button-secondary">
                    Manage access
                  </button>
                )}
              </article>
            );
          })}
        </div>
      )}

      {editingId === null && !message && canSave && suppliers.data?.length === 0 && !suppliers.loading && (
        <p className="text-sm text-amber-800">Add an active supplier before creating a tourism partner.</p>
      )}

      {formOpen && canSave && (
        <form onSubmit={save} className="space-y-4 rounded-lg border border-gray-200 bg-gray-50 p-4">
          <div className="flex items-center justify-between">
            <h3 className="font-medium text-gray-900">{editingId ? 'Manage tourism partner' : 'Add tourism partner'}</h3>
            <button type="button" onClick={closeForm} className="rounded p-1 text-gray-500 hover:bg-white" aria-label="Close partner form">
              <X size={18} />
            </button>
          </div>
          <div className="grid gap-3 md:grid-cols-2">
            <label className="text-sm font-medium text-gray-700">Partner name
              <input required maxLength={160} className="input-field mt-1" value={draft.name} onChange={event => setDraft(current => ({ ...current, name: event.target.value }))} />
            </label>
            <label className="text-sm font-medium text-gray-700">Supplier record
              <select required className="input-field mt-1" value={draft.supplierId} onChange={event => setDraft(current => ({ ...current, supplierId: event.target.value }))}>
                <option value="">Select a supplier</option>
                {(suppliers.data ?? []).map(supplier => <option key={supplier.id} value={supplier.id}>{supplier.name}</option>)}
              </select>
            </label>
            <label className="text-sm font-medium text-gray-700">Contact email
              <input type="email" maxLength={254} className="input-field mt-1" value={draft.contactEmail} onChange={event => setDraft(current => ({ ...current, contactEmail: event.target.value }))} />
            </label>
            <label className="text-sm font-medium text-gray-700">Contact phone
              <input type="tel" maxLength={40} className="input-field mt-1" value={draft.contactPhone} onChange={event => setDraft(current => ({ ...current, contactPhone: event.target.value }))} />
            </label>
            <label className="text-sm font-medium text-gray-700">Commission percentage
              <input type="number" min="0" max="100" step="0.01" required className="input-field mt-1" value={draft.commissionPercentage} onChange={event => setDraft(current => ({ ...current, commissionPercentage: event.target.value }))} />
            </label>
          </div>

          <div className="space-y-2">
            <div>
              <h4 className="text-sm font-medium text-gray-800">Portal user accounts</h4>
              <p className="text-xs text-gray-500">Only active accounts with the Tourism External Partner role can be linked. An account can belong to one partner.</p>
            </div>
            {users.loading ? <LoadingSpinner /> : eligibleUsers.length === 0 ? (
              <p className="rounded-lg bg-white p-3 text-sm text-gray-600">
                No eligible user accounts are available. Ask an Owner or Manager to assign the Tourism External Partner role in{' '}
                <Link className="font-medium text-brand-700 underline" to="/settings/users">Settings → Users</Link>.
              </p>
            ) : (
              <div className="max-h-48 space-y-1 overflow-y-auto rounded-lg border border-gray-200 bg-white p-3">
                {eligibleUsers.map(user => (
                  <label key={user.userAccountId} className="flex items-center gap-2 py-1 text-sm text-gray-700">
                    <input
                      type="checkbox"
                      checked={draft.userAccountIds.includes(user.userAccountId)}
                      disabled={!draft.isActive || (!user.hasExternalPartnerRole && !draft.userAccountIds.includes(user.userAccountId))}
                      onChange={event => toggleUser(user.userAccountId, event.target.checked)}
                    />
                    <span>{user.email}</span>
                    {!user.hasExternalPartnerRole && <span className="text-xs text-amber-700">role missing · uncheck to unlink</span>}
                  </label>
                ))}
              </div>
            )}
          </div>

          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="space-y-2">
              <label className="flex items-center gap-2 text-sm text-gray-700">
                <input type="checkbox" checked={draft.mayViewNetRates} onChange={event => setDraft(current => ({ ...current, mayViewNetRates: event.target.checked }))} />
                Allow linked users to view partner net rates
              </label>
              <label className="flex items-center gap-2 text-sm text-gray-700">
                <input type="checkbox" checked={draft.isActive} onChange={event => setDraft(current => ({ ...current, isActive: event.target.checked, userAccountIds: event.target.checked ? current.userAccountIds : [] }))} />
                Partner is active
              </label>
            </div>
            <div className="flex gap-2">
              <button type="button" onClick={closeForm} className="control-button-secondary">Cancel</button>
              <button type="submit" disabled={saving || suppliers.loading} className="control-button-primary flex items-center gap-2">
                <Save size={15} aria-hidden="true" /> {saving ? 'Saving…' : 'Save partner'}
              </button>
            </div>
          </div>
        </form>
      )}

    </section>
  );
}
