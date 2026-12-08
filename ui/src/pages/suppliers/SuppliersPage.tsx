import { useEffect, useState } from 'react';
import { Truck, Plus, CheckCircle, XCircle, FileText, Send } from 'lucide-react';
import {
  authApi,
  suppliersApi,
  inventoryApi,
  venuesApi,
  type ProcurementRequisitionDto,
  type PurchaseOrderDetailDto,
  type SupplierBeneficiaryChangeDto,
  type ProcurementDelegationDto,
} from '../../lib/services';
import { useApi } from '../../hooks/useApi';
import { LoadingSpinner, EmptyState, VenueSelector } from '../../components/shared';
import { Modal } from '../venues/VenuesPage';

const poStatusBadge: Record<string, string> = {
  Draft: 'bg-gray-100 text-gray-700', Submitted: 'bg-blue-100 text-blue-800',
  Received: 'bg-green-100 text-green-800', Cancelled: 'bg-red-100 text-red-700',
};

export function SuppliersPage() {
  const [venueId, setVenueId] = useState('');
  const [tab, setTab] = useState<'suppliers' | 'orders' | 'requisitions' | 'approvals' | 'beneficiaries' | 'delegations'>('suppliers');

  // Suppliers
  const { data: suppliers, loading: suppliersLoading, refresh: refreshSuppliers } = useApi(
    () => suppliersApi.listSuppliers(true, { page: 1, pageSize: 100 }),
    []
  );

  // Purchase Orders
  const { data: orders, loading: ordersLoading, refresh: refreshOrders } = useApi(
    () => suppliersApi.listPurchaseOrders({ ...(venueId ? { venueId } : {}), page: 1, pageSize: 100 }),
    [venueId]
  );
  const { data: requisitions, loading: requisitionsLoading, refresh: refreshRequisitions } = useApi(
    () => suppliersApi.listRequisitions({ ...(venueId ? { venueId } : {}) }),
    [venueId]
  );
  const { data: selectedVenue } = useApi(
    () => venueId ? venuesApi.get(venueId) : Promise.resolve(null),
    [venueId]
  );
  const { data: currencies } = useApi(() => suppliersApi.currencies(), []);

  // Inventory items (for PO lines)
  const { data: inventoryItems } = useApi(
    () => venueId
      ? inventoryApi.list({ venueId, page: 1, pageSize: 100 })
      : Promise.resolve({ items: [], page: 1, pageSize: 100, totalCount: 0, totalPages: 0 }),
    [venueId]
  );

  const [showCreateSupplier, setShowCreateSupplier] = useState(false);
  const [showCreatePO, setShowCreatePO] = useState(false);
  const [supplierForm, setSupplierForm] = useState({ name: '', contactName: '', email: '', phone: '', address: '' });
  const [poForm, setPoForm] = useState({ supplierId: '', expectedDeliveryDate: '', notes: '', requisitionId: '' });
  const [poLines, setPoLines] = useState<{ inventoryItemId: string; quantityOrdered: string; unitCost: string }[]>([{ inventoryItemId: '', quantityOrdered: '1', unitCost: '0' }]);
  const [creating, setCreating] = useState(false);
  const [formError, setFormError] = useState<string | null>(null);
  const [successMsg, setSuccessMsg] = useState<string | null>(null);
  const [requisitionForm, setRequisitionForm] = useState({
    title: '', currencyCode: '', departmentCode: '', costCenterCode: '', notes: '',
  });
  const [requisitionLines, setRequisitionLines] = useState([{
    inventoryItemId: '', description: '', quantity: '1', unit: '', estimatedUnitCost: '0',
    budgetCode: '', costCenterCode: '',
  }]);
  const [creatingRequisition, setCreatingRequisition] = useState(false);
  const [approvalInbox, setApprovalInbox] = useState<{
    id: string; documentType: string; documentId: string; approvalStep: number; approverRole: string;
    requisition: ProcurementRequisitionDto;
  }[]>([]);
  const [approvalLoading, setApprovalLoading] = useState(false);
  const [rejectionReasons, setRejectionReasons] = useState<Record<string, string>>({});
  const [receiptOrder, setReceiptOrder] = useState<PurchaseOrderDetailDto | null>(null);
  const [receiptLines, setReceiptLines] = useState<Record<string, {
    received: string; accepted: string; notes: string;
  }>>({});
  const [beneficiaryChanges, setBeneficiaryChanges] = useState<SupplierBeneficiaryChangeDto[]>([]);
  const [delegations, setDelegations] = useState<ProcurementDelegationDto[]>([]);
  const [users, setUsers] = useState<{ id: string; email: string; role: string; isActive: boolean }[]>([]);
  const [beneficiaryForm, setBeneficiaryForm] = useState({
    supplierId: '', action: 'Create', label: '', provider: 'Eganow', partnerCode: '',
    accountType: 'mobile_money', accountName: '', accountNumber: '', currencyCode: 'GHS', isActive: true,
  });
  const [delegationForm, setDelegationForm] = useState({
    delegatorUserId: '', delegateUserId: '', validFrom: new Date().toISOString().slice(0, 16), validTo: '',
  });

  const handleCreateSupplier = async () => {
    if (!supplierForm.name.trim()) return;
    setCreating(true);
    setFormError(null);
    try {
      await suppliersApi.createSupplier({
        name: supplierForm.name,
        contactName: supplierForm.contactName || undefined,
        email: supplierForm.email || undefined,
        phone: supplierForm.phone || undefined,
        address: supplierForm.address || undefined,
      });
      setShowCreateSupplier(false);
      setSupplierForm({ name: '', contactName: '', email: '', phone: '', address: '' });
      setSuccessMsg('Supplier created successfully');
      setTimeout(() => setSuccessMsg(null), 3000);
      refreshSuppliers();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Failed to create supplier');
    } finally {
      setCreating(false);
    }
  };

  const handleCreatePO = async () => {
    if (!venueId || !poForm.supplierId || !poForm.expectedDeliveryDate) return;
    const validLines = poLines.filter(l => l.inventoryItemId && parseFloat(l.quantityOrdered) > 0);
    if (validLines.length === 0) { setFormError('Add at least one line item'); return; }
    setCreating(true);
    setFormError(null);
    try {
      await suppliersApi.createPurchaseOrder({
        venueId,
        supplierId: poForm.supplierId,
        expectedDeliveryDate: new Date(poForm.expectedDeliveryDate).toISOString(),
        notes: poForm.notes || undefined,
        requisitionId: poForm.requisitionId || null,
        lines: validLines.map(l => ({
          inventoryItemId: l.inventoryItemId,
          quantityOrdered: parseFloat(l.quantityOrdered),
          unitCost: parseFloat(l.unitCost) || 0,
        })),
      });
      setShowCreatePO(false);
      setPoForm({ supplierId: '', expectedDeliveryDate: '', notes: '', requisitionId: '' });
      setPoLines([{ inventoryItemId: '', quantityOrdered: '1', unitCost: '0' }]);
      setSuccessMsg('Purchase order created');
      setTimeout(() => setSuccessMsg(null), 3000);
      refreshOrders();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Failed to create purchase order');
    } finally {
      setCreating(false);
    }
  };

  const handleReceive = async (id: string) => {
    try {
      const detail = await suppliersApi.getPurchaseOrder(id);
      setReceiptOrder(detail);
      setReceiptLines(Object.fromEntries(detail.lines.map(line => {
        const remaining = Math.max(0, line.quantityOrdered - line.quantityReceived);
        return [line.id, { received: String(remaining), accepted: String(remaining), notes: '' }];
      })));
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not load purchase order receipt lines');
    }
  };

  const submitReceipt = async () => {
    if (!receiptOrder) return;
    const lines = receiptOrder.lines.map(line => ({
      purchaseOrderLineId: line.id,
      quantityReceived: Number(receiptLines[line.id]?.received ?? 0),
      quantityAccepted: Number(receiptLines[line.id]?.accepted ?? 0),
      rejectionNotes: receiptLines[line.id]?.notes.trim() || null,
    })).filter(line => line.quantityReceived > 0);
    if (lines.length === 0) {
      setFormError('Enter a received quantity for at least one purchase-order line.');
      return;
    }
    setCreating(true);
    setFormError(null);
    try {
      await suppliersApi.receivePurchaseOrderLines(receiptOrder.id, {
        idempotencyKey: crypto.randomUUID(),
        receiptDate: new Date().toISOString().slice(0, 10),
        closeWithShortage: false,
        lines,
      });
      setReceiptOrder(null);
      setSuccessMsg('Receipt recorded. Stock and GRNI were updated.');
      refreshOrders();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Failed to record goods receipt');
    } finally {
      setCreating(false);
    }
  };

  const createRequisition = async () => {
    if (!venueId || !requisitionForm.title.trim()) {
      setFormError('Choose a venue and enter a requisition title.');
      return;
    }
    const lines = requisitionLines.filter(line =>
      line.inventoryItemId && line.description.trim() && Number(line.quantity) > 0);
    if (lines.length === 0) {
      setFormError('Add at least one item with a description and positive quantity.');
      return;
    }
    const currencyCode = requisitionForm.currencyCode || selectedVenue?.currencyCode || '';
    if (!currencyCode) {
      setFormError('Select a supported currency before creating the requisition.');
      return;
    }
    setCreatingRequisition(true);
    setFormError(null);
    try {
      await suppliersApi.createRequisition({
        venueId,
        currencyCode,
        title: requisitionForm.title.trim(),
        notes: requisitionForm.notes.trim() || null,
        departmentCode: requisitionForm.departmentCode.trim() || null,
        costCenterCode: requisitionForm.costCenterCode.trim() || null,
        lines: lines.map(line => ({
          inventoryItemId: line.inventoryItemId,
          description: line.description.trim(),
          quantity: Number(line.quantity),
          unit: line.unit.trim() || null,
          estimatedUnitCost: Number(line.estimatedUnitCost) || 0,
          budgetCode: line.budgetCode.trim() || null,
          costCenterCode: line.costCenterCode.trim() || null,
        })),
      });
      setRequisitionForm({ title: '', currencyCode, departmentCode: '', costCenterCode: '', notes: '' });
      setRequisitionLines([{
        inventoryItemId: '', description: '', quantity: '1', unit: '', estimatedUnitCost: '0',
        budgetCode: '', costCenterCode: '',
      }]);
      setSuccessMsg('Requisition saved as a draft.');
      refreshRequisitions();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Failed to create requisition');
    } finally {
      setCreatingRequisition(false);
    }
  };

  const submitRequisition = async (id: string) => {
    try {
      await suppliersApi.submitRequisition(id, crypto.randomUUID());
      setSuccessMsg('Requisition submitted for approval.');
      refreshRequisitions();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not submit requisition');
    }
  };

  const loadApprovalInbox = async () => {
    setApprovalLoading(true);
    setFormError(null);
    try {
      setApprovalInbox(await suppliersApi.approvalInbox());
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not load approval inbox');
    } finally {
      setApprovalLoading(false);
    }
  };

  useEffect(() => {
    if (tab === 'approvals') void loadApprovalInbox();
  }, [tab]);

  useEffect(() => {
    if (tab === 'beneficiaries') {
      void suppliersApi.beneficiaryChanges()
        .then(setBeneficiaryChanges)
        .catch(err => setFormError(err instanceof Error ? err.message : 'Could not load beneficiary changes.'));
    }
    if (tab === 'delegations') {
      void Promise.all([suppliersApi.approvalDelegations(), authApi.listUsers()])
        .then(([rows, tenantUsers]) => {
          setDelegations(rows);
          setUsers(tenantUsers.filter(user => user.isActive));
        })
        .catch(err => setFormError(err instanceof Error ? err.message : 'Could not load delegations.'));
    }
  }, [tab]);

  const decideRequisition = async (id: string, decision: 'Approved' | 'Rejected') => {
    const reason = rejectionReasons[id]?.trim() ?? '';
    if (decision === 'Rejected' && !reason) {
      setFormError('Enter a reason before rejecting the requisition.');
      return;
    }
    try {
      await suppliersApi.decideRequisition(id, decision, decision === 'Rejected' ? reason : null);
      setSuccessMsg(decision === 'Approved' ? 'Requisition approved.' : 'Requisition rejected.');
      await loadApprovalInbox();
      refreshRequisitions();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not record approval decision');
    }
  };

  const handleSubmit = async (id: string) => {
    try {
      await suppliersApi.submitPurchaseOrder(id);
      setSuccessMsg('Purchase order submitted');
      setTimeout(() => setSuccessMsg(null), 3000);
      refreshOrders();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Failed to submit order');
    }
  };

  const handleCancel = async (id: string) => {
    try {
      await suppliersApi.cancelPurchaseOrder(id);
      setSuccessMsg('Purchase order cancelled');
      setTimeout(() => setSuccessMsg(null), 3000);
      refreshOrders();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Failed to cancel order');
    }
  };

  const addPOLine = () => setPoLines([...poLines, { inventoryItemId: '', quantityOrdered: '1', unitCost: '0' }]);
  const removePOLine = (idx: number) => setPoLines(poLines.filter((_, i) => i !== idx));
  const updatePOLine = (idx: number, field: string, value: string) => {
    setPoLines(poLines.map((l, i) => i === idx ? { ...l, [field]: value } : l));
  };

  const loadRequisitionIntoPo = async (requisitionId: string) => {
    setPoForm(form => ({ ...form, requisitionId }));
    setFormError(null);
    if (!requisitionId) {
      setPoLines([{ inventoryItemId: '', quantityOrdered: '1', unitCost: '0' }]);
      return;
    }
    try {
      const requisition = await suppliersApi.getRequisition(requisitionId);
      setPoLines((requisition.lines ?? []).map(line => ({
        inventoryItemId: line.inventoryItemId ?? '',
        quantityOrdered: String(line.quantity),
        unitCost: String(line.estimatedUnitCost),
      })));
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not load approved requisition');
    }
  };

  const submitBeneficiaryChange = async () => {
    if (!beneficiaryForm.supplierId || !beneficiaryForm.label.trim() ||
        !beneficiaryForm.accountName.trim() || !beneficiaryForm.accountNumber.trim()) {
      setFormError('Choose a supplier and complete beneficiary label, account name, and account number.');
      return;
    }
    setCreating(true);
    setFormError(null);
    try {
      await suppliersApi.submitBeneficiaryChange(
        beneficiaryForm.supplierId,
        {
          action: beneficiaryForm.action,
          beneficiaryId: null,
          label: beneficiaryForm.label,
          provider: beneficiaryForm.provider,
          partnerCode: beneficiaryForm.partnerCode || null,
          accountType: beneficiaryForm.accountType,
          accountName: beneficiaryForm.accountName,
          accountNumber: beneficiaryForm.accountNumber,
          currencyCode: beneficiaryForm.currencyCode,
          isActive: beneficiaryForm.isActive,
        },
        crypto.randomUUID(),
      );
      setBeneficiaryForm({
        supplierId: '', action: 'Create', label: '', provider: 'Eganow', partnerCode: '',
        accountType: 'mobile_money', accountName: '', accountNumber: '', currencyCode: 'GHS', isActive: true,
      });
      setSuccessMsg('Beneficiary change submitted for Owner approval.');
      setBeneficiaryChanges(await suppliersApi.beneficiaryChanges());
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not submit beneficiary change.');
    } finally {
      setCreating(false);
    }
  };

  const decideBeneficiaryChange = async (id: string, decision: 'Approved' | 'Rejected') => {
    setCreating(true);
    setFormError(null);
    try {
      await suppliersApi.decideBeneficiaryChange(id, decision, decision === 'Rejected' ? 'Rejected in supplier workflow.' : null);
      setSuccessMsg(decision === 'Approved' ? 'Beneficiary change approved.' : 'Beneficiary change rejected.');
      setBeneficiaryChanges(await suppliersApi.beneficiaryChanges());
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not decide beneficiary change.');
    } finally {
      setCreating(false);
    }
  };

  const createDelegation = async () => {
    if (!delegationForm.delegatorUserId || !delegationForm.delegateUserId || !delegationForm.validFrom) {
      setFormError('Choose both users and a valid-from time.');
      return;
    }
    setCreating(true);
    setFormError(null);
    try {
      await suppliersApi.createApprovalDelegation({
        delegatorUserId: delegationForm.delegatorUserId,
        delegateUserId: delegationForm.delegateUserId,
        validFrom: new Date(delegationForm.validFrom).toISOString(),
        validTo: delegationForm.validTo ? new Date(delegationForm.validTo).toISOString() : null,
      });
      setDelegationForm({ delegatorUserId: '', delegateUserId: '', validFrom: new Date().toISOString().slice(0, 16), validTo: '' });
      setSuccessMsg('Approval delegation created.');
      setDelegations(await suppliersApi.approvalDelegations());
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not create approval delegation.');
    } finally {
      setCreating(false);
    }
  };

  const allSuppliers = suppliers?.items ?? [];
  const allOrders = orders?.items ?? [];
  const allItems = inventoryItems?.items ?? [];

  return (
    <div className="space-y-6">
      <div className="flex items-center gap-4">
        <label className="text-sm font-medium text-gray-700">Venue:</label>
        <VenueSelector value={venueId} onChange={setVenueId} />
      </div>

      {successMsg && <div className="bg-green-50 text-green-700 text-sm p-3 rounded-lg">{successMsg}</div>}
      {formError && <div role="alert" className="bg-red-50 text-red-600 text-sm p-3 rounded-lg">{formError}</div>}

      {/* Tabs */}
      <div className="workspace-tabs" role="group" aria-label="Supplier workspace">
        <button aria-pressed={tab === 'suppliers'} onClick={() => setTab('suppliers')} className="workspace-tab">
          <Truck size={14} className="inline mr-1" /> Suppliers ({allSuppliers.length})
        </button>
        <button aria-pressed={tab === 'orders'} onClick={() => setTab('orders')} className="workspace-tab">
          <FileText size={14} className="inline mr-1" /> Purchase Orders ({allOrders.length})
        </button>
        <button aria-pressed={tab === 'requisitions'} onClick={() => setTab('requisitions')} className="workspace-tab">
          Requisitions ({requisitions?.length ?? 0})
        </button>
        <button aria-pressed={tab === 'approvals'} onClick={() => setTab('approvals')} className="workspace-tab">
          Approvals ({approvalInbox.length})
        </button>
        <button aria-pressed={tab === 'beneficiaries'} onClick={() => setTab('beneficiaries')} className="workspace-tab">
          Beneficiaries
        </button>
        <button aria-pressed={tab === 'delegations'} onClick={() => setTab('delegations')} className="workspace-tab">
          Delegations
        </button>
      </div>

      {tab === 'requisitions' && (
        <div className="space-y-5">
          <div className="card space-y-4 p-5">
            <div>
              <h2 className="font-semibold">Create requisition</h2>
              <p className="text-sm text-gray-500">Draft requests are submitted to the configured amount and role approval chain.</p>
            </div>
            <div className="grid gap-3 md:grid-cols-3">
              <input className="input" placeholder="Requisition title" aria-label="Requisition title"
                value={requisitionForm.title} onChange={event => setRequisitionForm(form => ({ ...form, title: event.target.value }))} />
              <select className="input" aria-label="Requisition currency" value={requisitionForm.currencyCode || selectedVenue?.currencyCode || ''}
                onChange={event => setRequisitionForm(form => ({ ...form, currencyCode: event.target.value }))}>
                <option value="">Select currency</option>
                {(currencies ?? []).map(currency => <option key={currency.code} value={currency.code}>{currency.code} — {currency.name}</option>)}
              </select>
              <input className="input" placeholder="Department" aria-label="Department"
                value={requisitionForm.departmentCode} onChange={event => setRequisitionForm(form => ({ ...form, departmentCode: event.target.value }))} />
              <input className="input" placeholder="Cost centre" aria-label="Cost centre"
                value={requisitionForm.costCenterCode} onChange={event => setRequisitionForm(form => ({ ...form, costCenterCode: event.target.value }))} />
              <input className="input md:col-span-2" placeholder="Notes (optional)" aria-label="Requisition notes"
                value={requisitionForm.notes} onChange={event => setRequisitionForm(form => ({ ...form, notes: event.target.value }))} />
            </div>
            <div className="space-y-3">
              <div className="flex items-center justify-between">
                <h3 className="text-sm font-medium">Requested items</h3>
                <button type="button" className="text-sm text-brand-700 hover:underline" onClick={() => setRequisitionLines(lines => [
                  ...lines, { inventoryItemId: '', description: '', quantity: '1', unit: '', estimatedUnitCost: '0', budgetCode: '', costCenterCode: '' },
                ])}>Add line</button>
              </div>
              {requisitionLines.map((line, index) => (
                <div key={index} className="grid gap-2 rounded-md border border-gray-200 p-3 md:grid-cols-6">
                  <select className="input md:col-span-2" aria-label={`Inventory item ${index + 1}`} value={line.inventoryItemId}
                    onChange={event => setRequisitionLines(lines => lines.map((item, row) => row === index
                      ? { ...item, inventoryItemId: event.target.value, description: allItems.find(option => option.id === event.target.value)?.name ?? item.description }
                      : item))}>
                    <option value="">Select venue inventory</option>
                    {allItems.map(item => <option key={item.id} value={item.id}>{item.name}</option>)}
                  </select>
                  <input className="input" placeholder="Description" aria-label={`Item description ${index + 1}`} value={line.description}
                    onChange={event => setRequisitionLines(lines => lines.map((item, row) => row === index ? { ...item, description: event.target.value } : item))} />
                  <input className="input" type="number" min="0.0001" step="0.0001" placeholder="Quantity" aria-label={`Quantity ${index + 1}`} value={line.quantity}
                    onChange={event => setRequisitionLines(lines => lines.map((item, row) => row === index ? { ...item, quantity: event.target.value } : item))} />
                  <input className="input" type="number" min="0" step="0.0001" placeholder="Estimated unit cost" aria-label={`Estimated unit cost ${index + 1}`} value={line.estimatedUnitCost}
                    onChange={event => setRequisitionLines(lines => lines.map((item, row) => row === index ? { ...item, estimatedUnitCost: event.target.value } : item))} />
                  <div className="flex gap-2">
                    <input className="input min-w-0" placeholder="Budget code" aria-label={`Budget code ${index + 1}`} value={line.budgetCode}
                      onChange={event => setRequisitionLines(lines => lines.map((item, row) => row === index ? { ...item, budgetCode: event.target.value } : item))} />
                    {requisitionLines.length > 1 && <button type="button" className="text-red-600" aria-label={`Remove requisition line ${index + 1}`}
                      onClick={() => setRequisitionLines(lines => lines.filter((_, row) => row !== index))}><XCircle size={16} /></button>}
                  </div>
                </div>
              ))}
            </div>
            <div className="flex justify-end">
              <button type="button" className="btn-primary" disabled={creatingRequisition || !venueId || !requisitionForm.title.trim()}
                onClick={() => void createRequisition()}>{creatingRequisition ? 'Saving…' : 'Save draft requisition'}</button>
            </div>
          </div>
          {requisitionsLoading ? <LoadingSpinner /> : (requisitions?.length ?? 0) === 0 ? (
            <EmptyState title="No requisitions" description="Create a draft above, then submit it for approval." />
          ) : (
            <div className="card overflow-x-auto">
              <table className="w-full text-left text-sm">
                <thead className="bg-gray-50 text-xs uppercase text-gray-500"><tr>
                  <th className="px-4 py-3">Request</th><th className="px-4 py-3">Department</th>
                  <th className="px-4 py-3">Total</th><th className="px-4 py-3">Status</th><th className="px-4 py-3">Action</th>
                </tr></thead>
                <tbody className="divide-y divide-gray-100">{requisitions?.map(item => (
                  <tr key={item.id}>
                    <td className="px-4 py-3"><strong>{item.title}</strong><p className="text-xs text-gray-500">{item.createdAt.slice(0, 10)}</p></td>
                    <td className="px-4 py-3">{item.departmentCode ?? '—'}</td>
                    <td className="px-4 py-3 tabular-nums">{item.estimatedTotal.toFixed(2)} {item.currencyCode}</td>
                    <td className="px-4 py-3">{item.status}</td>
                    <td className="px-4 py-3">{item.status === 'Draft' && item.requestedByUserId && (
                      <button type="button" className="text-sm font-medium text-brand-700 hover:underline" onClick={() => void submitRequisition(item.id)}>Submit for approval</button>
                    )}</td>
                  </tr>
                ))}</tbody>
              </table>
            </div>
          )}
        </div>
      )}

      {tab === 'approvals' && (
        <div className="space-y-4">
          <div className="flex items-center justify-between">
            <div><h2 className="font-semibold">Approval inbox</h2><p className="text-sm text-gray-500">Only the current approval step is actionable.</p></div>
            <button type="button" className="btn-secondary" disabled={approvalLoading} onClick={() => void loadApprovalInbox()}>Refresh inbox</button>
          </div>
          {approvalLoading ? <LoadingSpinner /> : approvalInbox.length === 0 ? (
            <EmptyState title="No approvals waiting" description="Eligible requisitions will appear here when submitted." />
          ) : approvalInbox.map(item => (
            <div key={item.id} className="card space-y-3 p-4">
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div>
                  <h3 className="font-semibold">{item.requisition.title}</h3>
                  <p className="text-sm text-gray-500">Step {item.approvalStep} · {item.approverRole} · {item.requisition.currencyCode} {item.requisition.estimatedTotal.toFixed(2)}</p>
                  <p className="mt-1 text-xs text-gray-500">Requested by {item.requisition.requestedByUserId}</p>
                </div>
                <div className="flex gap-2">
                  <button type="button" className="btn-primary" onClick={() => void decideRequisition(item.documentId, 'Approved')}>Approve</button>
                </div>
              </div>
              <div className="flex flex-wrap gap-2">
                <input className="input min-w-56 flex-1" aria-label={`Rejection reason for ${item.requisition.title}`}
                  placeholder="Reason required to reject" value={rejectionReasons[item.documentId] ?? ''}
                  onChange={event => setRejectionReasons(current => ({ ...current, [item.documentId]: event.target.value }))} />
                <button type="button" className="btn-secondary text-red-700" onClick={() => void decideRequisition(item.documentId, 'Rejected')}>Reject</button>
              </div>
            </div>
          ))}
        </div>
      )}

      {tab === 'beneficiaries' && (
        <div className="space-y-5">
          <div className="card space-y-4 p-5">
            <div><h2 className="font-semibold">Submit supplier beneficiary change</h2><p className="text-sm text-gray-500">Sensitive payout details require separate Owner approval and are never reused for platform subscriptions.</p></div>
            <div className="grid gap-3 md:grid-cols-3">
              <select className="input" aria-label="Beneficiary supplier" value={beneficiaryForm.supplierId}
                onChange={event => setBeneficiaryForm(form => ({ ...form, supplierId: event.target.value }))}>
                <option value="">Select supplier</option>{allSuppliers.map(supplier => <option key={supplier.id} value={supplier.id}>{supplier.name}</option>)}
              </select>
              <select className="input" aria-label="Beneficiary action" value={beneficiaryForm.action}
                onChange={event => setBeneficiaryForm(form => ({ ...form, action: event.target.value }))}>
                <option>Create</option><option>Update</option><option>Deactivate</option>
              </select>
              <input className="input" placeholder="Beneficiary label" value={beneficiaryForm.label}
                onChange={event => setBeneficiaryForm(form => ({ ...form, label: event.target.value }))} />
              <input className="input" placeholder="Provider" value={beneficiaryForm.provider}
                onChange={event => setBeneficiaryForm(form => ({ ...form, provider: event.target.value }))} />
              <input className="input" placeholder="Partner code" value={beneficiaryForm.partnerCode}
                onChange={event => setBeneficiaryForm(form => ({ ...form, partnerCode: event.target.value }))} />
              <select className="input" aria-label="Beneficiary account type" value={beneficiaryForm.accountType}
                onChange={event => setBeneficiaryForm(form => ({ ...form, accountType: event.target.value }))}>
                <option value="mobile_money">Mobile money</option><option value="bank">Bank</option>
              </select>
              <input className="input" placeholder="Account name" value={beneficiaryForm.accountName}
                onChange={event => setBeneficiaryForm(form => ({ ...form, accountName: event.target.value }))} />
              <input className="input" placeholder="Account number" value={beneficiaryForm.accountNumber}
                onChange={event => setBeneficiaryForm(form => ({ ...form, accountNumber: event.target.value }))} />
              <input className="input" placeholder="Currency" value={beneficiaryForm.currencyCode}
                onChange={event => setBeneficiaryForm(form => ({ ...form, currencyCode: event.target.value.toUpperCase() }))} />
            </div>
            <div className="flex justify-end"><button type="button" className="btn-primary" disabled={creating}
              onClick={() => void submitBeneficiaryChange()}>{creating ? 'Submitting…' : 'Submit for approval'}</button></div>
          </div>
          <div className="card overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead className="bg-gray-50 text-xs uppercase text-gray-500"><tr><th className="px-4 py-3">Supplier</th><th className="px-4 py-3">Action</th><th className="px-4 py-3">Label</th><th className="px-4 py-3">Account</th><th className="px-4 py-3">Action</th></tr></thead>
              <tbody className="divide-y divide-gray-100">
                {beneficiaryChanges.map(change => (
                  <tr key={change.id}>
                    <td className="px-4 py-3">{allSuppliers.find(supplier => supplier.id === change.supplierId)?.name ?? change.supplierId.slice(0, 8)}</td>
                    <td className="px-4 py-3">{change.requestedAction}</td>
                    <td className="px-4 py-3">{change.label}</td>
                    <td className="px-4 py-3">{change.accountNumberMasked} · {change.currencyCode}</td>
                    <td className="px-4 py-3">
                      <div className="flex gap-2"><button type="button" className="text-green-700" disabled={creating}
                        onClick={() => void decideBeneficiaryChange(change.id, 'Approved')}>Approve</button>
                        <button type="button" className="text-red-700" disabled={creating}
                          onClick={() => void decideBeneficiaryChange(change.id, 'Rejected')}>Reject</button></div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
            {beneficiaryChanges.length === 0 && <EmptyState title="No beneficiary changes" description="Submit a payout-account change for approval." />}
          </div>
        </div>
      )}

      {tab === 'delegations' && (
        <div className="space-y-5">
          <div className="card space-y-4 p-5">
            <div><h2 className="font-semibold">Approval delegation</h2><p className="text-sm text-gray-500">Delegate an approver’s authority for an effective time range. Identity and start time are immutable.</p></div>
            <div className="grid gap-3 md:grid-cols-4">
              <select className="input" aria-label="Delegator" value={delegationForm.delegatorUserId}
                onChange={event => setDelegationForm(form => ({ ...form, delegatorUserId: event.target.value }))}>
                <option value="">Delegator</option>{users.map(user => <option key={user.id} value={user.id}>{user.email}</option>)}
              </select>
              <select className="input" aria-label="Delegate" value={delegationForm.delegateUserId}
                onChange={event => setDelegationForm(form => ({ ...form, delegateUserId: event.target.value }))}>
                <option value="">Delegate</option>{users.map(user => <option key={user.id} value={user.id}>{user.email}</option>)}
              </select>
              <input className="input" type="datetime-local" aria-label="Delegation valid from" value={delegationForm.validFrom}
                onChange={event => setDelegationForm(form => ({ ...form, validFrom: event.target.value }))} />
              <input className="input" type="datetime-local" aria-label="Delegation valid to" value={delegationForm.validTo}
                onChange={event => setDelegationForm(form => ({ ...form, validTo: event.target.value }))} />
            </div>
            <div className="flex justify-end"><button type="button" className="btn-primary" disabled={creating}
              onClick={() => void createDelegation()}>{creating ? 'Creating…' : 'Create delegation'}</button></div>
          </div>
          <div className="card divide-y divide-gray-100">
            {delegations.map(delegation => (
              <div key={delegation.id} className="flex flex-wrap items-center justify-between gap-3 p-4">
                <div><p className="font-medium">{users.find(user => user.id === delegation.delegatorUserId)?.email ?? delegation.delegatorUserId.slice(0, 8)} → {users.find(user => user.id === delegation.delegateUserId)?.email ?? delegation.delegateUserId.slice(0, 8)}</p>
                  <p className="text-xs text-gray-500">{new Date(delegation.validFrom).toLocaleString()} · {delegation.validTo ? `ends ${new Date(delegation.validTo).toLocaleString()}` : 'no end time'}</p></div>
                {!delegation.validTo && <button type="button" className="btn-secondary text-red-700" disabled={creating}
                  onClick={async () => {
                    try {
                      await suppliersApi.endApprovalDelegation(delegation.id, new Date().toISOString());
                      setDelegations(await suppliersApi.approvalDelegations());
                      setSuccessMsg('Delegation ended.');
                    } catch (err) { setFormError(err instanceof Error ? err.message : 'Could not end delegation.'); }
                  }}>End delegation</button>}
              </div>
            ))}
            {delegations.length === 0 && <EmptyState title="No delegation rules" description="Create a time-bounded approval delegation." />}
          </div>
        </div>
      )}

      {/* Suppliers Tab */}
      {tab === 'suppliers' && (
        <>
          <div className="flex justify-end">
            <button onClick={() => setShowCreateSupplier(true)} className="btn-primary flex items-center gap-2"><Plus size={16} /> Add Supplier</button>
          </div>
          {suppliersLoading ? <LoadingSpinner /> : allSuppliers.length === 0 ? (
            <EmptyState title="No suppliers" description="Add suppliers to manage purchase orders." />
          ) : (
            <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
              {allSuppliers.map(s => (
                <div key={s.id} className="card p-4">
                  <div className="flex items-center gap-3">
                    <div className="w-10 h-10 bg-blue-100 rounded-full flex items-center justify-center">
                      <Truck size={18} className="text-blue-600" />
                    </div>
                    <div>
                      <p className="font-semibold text-gray-900">{s.name}</p>
                      {s.contactName && <p className="text-xs text-gray-500">{s.contactName}</p>}
                    </div>
                  </div>
                  <div className="mt-2 text-xs text-gray-500 space-y-1">
                    {s.email && <p>{s.email}</p>}
                    {s.phone && <p>{s.phone}</p>}
                    {s.address && <p>{s.address}</p>}
                  </div>
                </div>
              ))}
            </div>
          )}
        </>
      )}

      {/* Purchase Orders Tab */}
      {tab === 'orders' && (
        <>
          <div className="flex justify-end">
            {venueId && <button onClick={() => setShowCreatePO(true)} className="btn-primary flex items-center gap-2"><Plus size={16} /> New PO</button>}
          </div>
          {ordersLoading ? <LoadingSpinner /> : allOrders.length === 0 ? (
            <EmptyState title="No purchase orders" description="Create a purchase order to restock inventory." />
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead><tr className="border-b text-left text-gray-500">
                  <th className="pb-2">Supplier</th><th className="pb-2">Status</th><th className="pb-2">Total</th>
                  <th className="pb-2">Expected</th><th className="pb-2">Received</th><th className="pb-2">Actions</th>
                </tr></thead>
                <tbody>
                  {allOrders.map(po => (
                    <tr key={po.id} className="border-b border-gray-100">
                      <td className="py-3 font-medium">{po.supplierName}</td>
                      <td className="py-3"><span className={`text-xs px-2 py-1 rounded-full ${poStatusBadge[po.status] || ''}`}>{po.status}</span></td>
                      <td className="py-3">${po.totalCost.toFixed(2)}</td>
                      <td className="py-3">{new Date(po.expectedDeliveryDate).toLocaleDateString(undefined, { timeZone: 'UTC' })}</td>
                      <td className="py-3">{po.receivedAt ? new Date(po.receivedAt).toLocaleDateString() : '—'}</td>
                      <td className="py-3">
                        <div className="flex flex-wrap gap-2">
                          {po.status === 'Draft' && (
                            <button onClick={() => handleSubmit(po.id)} className="text-xs bg-blue-50 text-blue-700 px-2 py-1 rounded-sm hover:bg-blue-100">
                              <Send size={12} className="inline mr-1" /> Submit
                            </button>
                          )}
                          {po.status === 'Submitted' && (
                            <button onClick={() => handleReceive(po.id)} className="text-xs bg-green-50 text-green-700 px-2 py-1 rounded-sm hover:bg-green-100">
                              <CheckCircle size={12} className="inline mr-1" /> Receive
                            </button>
                          )}
                          {(po.status === 'Draft' || po.status === 'Submitted') && (
                            <button onClick={() => handleCancel(po.id)} className="text-xs bg-red-50 text-red-700 px-2 py-1 rounded-sm hover:bg-red-100">
                              <XCircle size={12} className="inline mr-1" /> Cancel
                            </button>
                          )}
                        </div>
                        {po.status === 'Received' && (
                          <p className="text-xs text-gray-500 mt-1">
                            Inventory received. <a href="/finance" className="text-blue-600 hover:underline">Finance &gt; Workflows</a> can create/link supplier AP invoices for received POs.
                          </p>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </>
      )}

      {/* Create Supplier Modal */}
      {showCreateSupplier && (
        <Modal title="Add Supplier" onClose={() => setShowCreateSupplier(false)}>
          <div className="space-y-3">
            <input placeholder="Supplier name *" value={supplierForm.name} onChange={(e) => setSupplierForm({ ...supplierForm, name: e.target.value })} className="input"  aria-label="Supplier name"/>
            <input placeholder="Contact name" value={supplierForm.contactName} onChange={(e) => setSupplierForm({ ...supplierForm, contactName: e.target.value })} className="input"  aria-label="Contact name"/>
            <div className="grid grid-cols-2 gap-3">
              <input placeholder="Email" type="email" value={supplierForm.email} onChange={(e) => setSupplierForm({ ...supplierForm, email: e.target.value })} className="input"  aria-label="Email"/>
              <input placeholder="Phone" value={supplierForm.phone} onChange={(e) => setSupplierForm({ ...supplierForm, phone: e.target.value })} className="input"  aria-label="Phone"/>
            </div>
            <input placeholder="Address" value={supplierForm.address} onChange={(e) => setSupplierForm({ ...supplierForm, address: e.target.value })} className="input"  aria-label="Address"/>
            <div className="flex justify-end gap-2 pt-2">
              <button onClick={() => setShowCreateSupplier(false)} className="btn-secondary">Cancel</button>
              <button onClick={handleCreateSupplier} disabled={creating} className="btn-primary">{creating ? 'Creating...' : 'Create'}</button>
            </div>
          </div>
        </Modal>
      )}

      {/* Create PO Modal */}
      {showCreatePO && (
        <Modal title="New Purchase Order" onClose={() => setShowCreatePO(false)}>
          <div className="space-y-3">
            <label className="block text-xs text-gray-600">Approved requisition
              <select value={poForm.requisitionId} onChange={(e) => void loadRequisitionIntoPo(e.target.value)} className="input mt-1" aria-label="Approved requisition">
                <option value="">Create directly (no requisition)</option>
                {(requisitions ?? []).filter(requisition => requisition.status === 'Approved').map(requisition => (
                  <option key={requisition.id} value={requisition.id}>{requisition.title} · {requisition.currencyCode} {requisition.estimatedTotal.toFixed(2)}</option>
                ))}
              </select>
              {poForm.requisitionId && <span className="mt-1 block">Selecting a requisition fills locked-to-match line values from its approved lines.</span>}
            </label>
            <select value={poForm.supplierId} onChange={(e) => setPoForm({ ...poForm, supplierId: e.target.value })} className="input" aria-label="Purchase order supplier">
              <option value="">Select supplier *</option>
              {allSuppliers.map(s => <option key={s.id} value={s.id}>{s.name}</option>)}
            </select>
            <div>
              <label className="text-xs text-gray-500">Expected delivery date *
              <input type="date" value={poForm.expectedDeliveryDate} onChange={(e) => setPoForm({ ...poForm, expectedDeliveryDate: e.target.value })} className="input" /></label>
            </div>
            <input placeholder="Notes" value={poForm.notes} onChange={(e) => setPoForm({ ...poForm, notes: e.target.value })} className="input"  aria-label="Notes"/>

            <div>
              <div className="flex justify-between items-center mb-2">
                <label className="text-xs font-medium text-gray-700">Line Items</label>
                {!poForm.requisitionId && <button onClick={addPOLine} className="text-xs text-brand-600 hover:text-brand-700">+ Add line</button>}
              </div>
              {poLines.map((line, idx) => (
                <div key={idx} className="flex gap-2 mb-2">
                  <select value={line.inventoryItemId} disabled={Boolean(poForm.requisitionId)} onChange={(e) => updatePOLine(idx, 'inventoryItemId', e.target.value)} className="input flex-1" aria-label="Line inventory Item ID">
                    <option value="">Select item</option>
                    {allItems.map(i => <option key={i.id} value={i.id}>{i.name} ({i.unit})</option>)}
                  </select>
                  <input type="number" placeholder="Qty" value={line.quantityOrdered} disabled={Boolean(poForm.requisitionId)} onChange={(e) => updatePOLine(idx, 'quantityOrdered', e.target.value)} className="input w-20"  aria-label="Line quantity Ordered"/>
                  <input type="number" step="0.01" placeholder="Cost" value={line.unitCost} disabled={Boolean(poForm.requisitionId)} onChange={(e) => updatePOLine(idx, 'unitCost', e.target.value)} className="input w-24"  aria-label="Line unit Cost"/>
                  {!poForm.requisitionId && poLines.length > 1 && (
                    <button onClick={() => removePOLine(idx)} aria-label="Remove purchase order line" className="text-red-500 hover:text-red-700"><XCircle size={16} aria-hidden="true" /></button>
                  )}
                </div>
              ))}
            </div>

            <div className="flex justify-end gap-2 pt-2">
              <button onClick={() => setShowCreatePO(false)} className="btn-secondary">Cancel</button>
              <button onClick={handleCreatePO} disabled={creating} className="btn-primary">{creating ? 'Creating...' : 'Create PO'}</button>
            </div>
          </div>
        </Modal>
      )}

      {receiptOrder && (
        <Modal title={`Receive purchase order · ${receiptOrder.supplierName}`} onClose={() => setReceiptOrder(null)}>
          <div className="space-y-4">
            <p className="text-sm text-gray-600">Record received and accepted quantities. Rejected quantities need a quality note; the receipt posts stock and GRNI once.</p>
            <div className="space-y-3">
              {receiptOrder.lines.map(line => {
                const values = receiptLines[line.id] ?? { received: '0', accepted: '0', notes: '' };
                const remaining = Math.max(0, line.quantityOrdered - line.quantityReceived);
                return (
                  <div key={line.id} className="grid gap-2 rounded-md border border-gray-200 p-3 sm:grid-cols-4">
                    <div className="sm:col-span-4">
                      <p className="font-medium">{line.itemName}</p>
                      <p className="text-xs text-gray-500">Ordered {line.quantityOrdered} · received {line.quantityReceived} · remaining {remaining}</p>
                    </div>
                    <label className="text-xs text-gray-600">Received
                      <input className="input mt-1" type="number" min="0" max={remaining} step="0.0001"
                        aria-label={`Quantity received for ${line.itemName}`} value={values.received}
                        onChange={event => setReceiptLines(current => ({
                          ...current,
                          [line.id]: { ...values, received: event.target.value },
                        }))} />
                    </label>
                    <label className="text-xs text-gray-600">Accepted
                      <input className="input mt-1" type="number" min="0" step="0.0001"
                        aria-label={`Quantity accepted for ${line.itemName}`} value={values.accepted}
                        onChange={event => setReceiptLines(current => ({
                          ...current,
                          [line.id]: { ...values, accepted: event.target.value },
                        }))} />
                    </label>
                    <label className="text-xs text-gray-600 sm:col-span-2">Quality / rejection note
                      <input className="input mt-1" aria-label={`Quality note for ${line.itemName}`} value={values.notes}
                        onChange={event => setReceiptLines(current => ({
                          ...current,
                          [line.id]: { ...values, notes: event.target.value },
                        }))} />
                    </label>
                  </div>
                );
              })}
            </div>
            <div className="flex justify-end gap-2">
              <button type="button" className="btn-secondary" onClick={() => setReceiptOrder(null)}>Cancel</button>
              <button type="button" className="btn-primary" disabled={creating} onClick={() => void submitReceipt()}>
                {creating ? 'Recording…' : 'Record receipt'}
              </button>
            </div>
          </div>
        </Modal>
      )}
    </div>
  );
}
