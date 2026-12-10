import { confirmAction } from '../../components/shared';
import { useState } from 'react';
import { CalendarClock, ChevronRight, Pencil, Plus, Trash2 } from 'lucide-react';
import { operationalShiftsApi, staffApi, type OperationalShiftDto } from '../../lib/services';
import { useApi } from '../../hooks/useApi';
import { EmptyState, ErrorBanner, LoadingSpinner, VenueSelector } from '../../components/shared';
import { Modal } from '../venues/VenuesPage';
import { PaginationControls } from '../../components/shared/PaginationControls';

type ShiftForm = {
  label: string; startsAt: string; endsAt: string; requiredHeadcount: string; requiredOperationalRoleId: string;
};
const emptyForm: ShiftForm = { label: '', startsAt: '', endsAt: '', requiredHeadcount: '1', requiredOperationalRoleId: '' };

function localDateTimeValue(value: string) {
  const date = new Date(value);
  date.setMinutes(date.getMinutes() - date.getTimezoneOffset());
  return date.toISOString().slice(0, 16);
}

export function OperationalShiftsPage() {
  const [venueId, setVenueId] = useState('');
  const { data: shifts, loading, error, refresh } = useApi(
    () => venueId ? operationalShiftsApi.list({ venueId }) : Promise.resolve([]),
    [venueId],
    !!venueId,
  );
  const { data: operationalRoles, loading: rolesLoading, error: rolesError } = useApi(
    () => staffApi.operationalRoles(),
  );
  const [editing, setEditing] = useState<OperationalShiftDto | null>(null);
  const [form, setForm] = useState<ShiftForm>(emptyForm);
  const [showModal, setShowModal] = useState(false);
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState('');
  const [formError, setFormError] = useState('');
  const [selectedShift, setSelectedShift] = useState<OperationalShiftDto | null>(null);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(10);

  const openCreate = () => {
    setEditing(null);
    setForm(emptyForm);
    setFormError('');
    setShowModal(true);
  };

  const openEdit = (shift: OperationalShiftDto) => {
    setEditing(shift);
    setForm({
      label: shift.label,
      startsAt: localDateTimeValue(shift.startsAt),
      endsAt: localDateTimeValue(shift.endsAt),
      requiredHeadcount: String(shift.requiredHeadcount),
      requiredOperationalRoleId: shift.requiredOperationalRoleId ?? '',
    });
    setFormError('');
    setShowModal(true);
  };

  const save = async () => {
    const headcount = Number(form.requiredHeadcount);
    if (!venueId || !form.label.trim() || !form.startsAt || !form.endsAt || !Number.isInteger(headcount) || headcount < 1) {
      setFormError('Enter a label, valid start and end times, and a whole-number headcount of at least one.');
      return;
    }
    if (new Date(form.endsAt) <= new Date(form.startsAt)) {
      setFormError('End time must be after start time.');
      return;
    }

    setSaving(true);
    setFormError('');
    setMessage('');
    try {
      const payload = {
        label: form.label.trim(),
        startsAt: new Date(form.startsAt).toISOString(),
        endsAt: new Date(form.endsAt).toISOString(),
        requiredHeadcount: headcount,
        updateRequiredOperationalRole: true,
        requiredOperationalRoleId: form.requiredOperationalRoleId || null,
      };
      if (editing) await operationalShiftsApi.update(editing.id, payload);
      else await operationalShiftsApi.create({ venueId, ...payload });
      setEditing(null);
      setShowModal(false);
      setMessage(editing ? 'Shift template updated.' : 'Shift template created.');
      await refresh();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not save shift template.');
    } finally {
      setSaving(false);
    }
  };

  const remove = async (shift: OperationalShiftDto) => {
    if (!await confirmAction(`Delete "${shift.label}"? Shift templates with assignment history cannot be deleted.`)) return;
    setMessage('');
    setFormError('');
    try {
      await operationalShiftsApi.delete(shift.id);
      setMessage('Shift template deleted.');
      await refresh();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not delete shift template.');
    }
  };

  if (loading) return <LoadingSpinner message="Loading shift templates..." />;
  if (error) return <ErrorBanner error={error} onRetry={refresh} />;

  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-bold text-gray-900">Shift Templates</h1>
        <p className="mt-1 text-sm text-gray-500">Create venue shifts with times and staffing targets, then assign staff from Shift Assignments.</p>
      </div>
      <div className="flex items-center gap-4">
        <label className="text-sm font-medium text-gray-700">Venue:</label>
        <VenueSelector value={venueId} onChange={value => { setVenueId(value); setPage(1); }} />
      </div>
      {message && <p role="status" className="rounded-lg bg-green-50 p-3 text-sm text-green-700">{message}</p>}
      {formError && !editing && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700">{formError}</p>}
      {venueId && <div className="flex justify-end"><button type="button" className="btn-primary" onClick={openCreate}><Plus size={16} className="mr-1" />New Shift Template</button></div>}

      {!venueId ? <p className="text-sm text-gray-500">Select a venue to view and manage shift templates.</p> : (shifts ?? []).length === 0 ? (
        <EmptyState title="No shift templates" description="Create a shift template before assigning staff to it." />
      ) : (
        <div className="card overflow-hidden divide-y divide-gray-100">
          {(shifts ?? []).slice((page - 1) * pageSize, page * pageSize).map(shift => (
            <button key={shift.id} type="button" onClick={() => setSelectedShift(shift)} className="flex w-full flex-wrap items-center justify-between gap-3 px-4 py-3 text-left hover:bg-gray-50">
              <div className="flex items-start gap-3">
                <CalendarClock className="mt-1 text-brand-600" size={18} />
                <div>
                  <p className="font-medium text-gray-900">{shift.label}</p>
                  <p className="text-sm text-gray-500">{new Date(shift.startsAt).toLocaleString()} – {new Date(shift.endsAt).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}</p>
                  <p className="text-xs text-gray-500">{shift.assignedCount} assigned · target {shift.requiredHeadcount}</p>
                  <p className="text-xs text-gray-500">Required role: {shift.requiredOperationalRoleName || 'None'}</p>
                </div>
              </div>
              <span className="flex items-center gap-2 text-sm text-gray-500">Details <ChevronRight size={16} /></span>
            </button>
          ))}
          <PaginationControls page={page} pageSize={pageSize} total={(shifts ?? []).length} onPageChange={setPage} onPageSizeChange={size => { setPageSize(size); setPage(1); }} />
        </div>
      )}

      {selectedShift && <Modal onClose={() => setSelectedShift(null)} title={selectedShift.label}>
        <div className="space-y-4 text-sm">
          <p><span className="text-gray-500">Start:</span> {new Date(selectedShift.startsAt).toLocaleString()}</p>
          <p><span className="text-gray-500">End:</span> {new Date(selectedShift.endsAt).toLocaleString()}</p>
          <p><span className="text-gray-500">Staffing:</span> {selectedShift.assignedCount} assigned · target {selectedShift.requiredHeadcount}</p>
          <p><span className="text-gray-500">Required role:</span> {selectedShift.requiredOperationalRoleName || 'None'}</p>
          <div className="flex justify-end gap-2 border-t border-gray-100 pt-4">
            <button type="button" className="btn-ghost text-red-600" onClick={() => { const shift = selectedShift; setSelectedShift(null); void remove(shift); }}><Trash2 size={14} className="mr-1" />Delete</button>
            <button type="button" className="btn-primary" onClick={() => { const shift = selectedShift; setSelectedShift(null); openEdit(shift); }}><Pencil size={14} className="mr-1" />Edit</button>
          </div>
        </div>
      </Modal>}

      {showModal && (
        <Modal onClose={() => { setShowModal(false); setEditing(null); setFormError(''); }} title={editing ? 'Edit Shift Template' : 'New Shift Template'}>
          <div className="space-y-4">
            {formError && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700">{formError}</p>}
            <label className="block text-sm font-medium text-gray-700">Shift label<input className="input-field mt-1" required maxLength={120} value={form.label} onChange={event => setForm({ ...form, label: event.target.value })} placeholder="e.g. Friday Dinner Service" /></label>
            <div className="grid gap-4 sm:grid-cols-2">
              <label className="block text-sm font-medium text-gray-700">Starts at<input className="input-field mt-1" type="datetime-local" value={form.startsAt} onChange={event => setForm({ ...form, startsAt: event.target.value })} /></label>
              <label className="block text-sm font-medium text-gray-700">Ends at<input className="input-field mt-1" type="datetime-local" value={form.endsAt} onChange={event => setForm({ ...form, endsAt: event.target.value })} /></label>
            </div>
            <label className="block text-sm font-medium text-gray-700">Required headcount<input className="input-field mt-1" type="number" min="1" step="1" value={form.requiredHeadcount} onChange={event => setForm({ ...form, requiredHeadcount: event.target.value })} /></label>
            <label className="block text-sm font-medium text-gray-700">
              Required operational role
              <select
                className="input-field mt-1"
                value={form.requiredOperationalRoleId}
                onChange={event => setForm({ ...form, requiredOperationalRoleId: event.target.value })}
                disabled={rolesLoading || !!rolesError}
              >
                <option value="">No role requirement</option>
                {(operationalRoles ?? []).map(role => <option key={role.id} value={role.id}>{role.name}</option>)}
              </select>
              <span className="mt-1 block text-xs font-normal text-gray-500">When set, only staff with this qualification can be assigned. Untagged shifts remain unrestricted.</span>
              {rolesError && <span role="alert" className="mt-1 block text-xs font-normal text-red-700">{rolesError}</span>}
            </label>
            <div className="flex justify-end gap-3">
              <button type="button" className="btn-secondary" onClick={() => { setShowModal(false); setEditing(null); setFormError(''); }}>Cancel</button>
              <button type="button" className="btn-primary" disabled={saving} onClick={() => void save()}>{saving ? 'Saving...' : editing ? 'Save changes' : 'Create template'}</button>
            </div>
          </div>
        </Modal>
      )}
    </div>
  );
}
