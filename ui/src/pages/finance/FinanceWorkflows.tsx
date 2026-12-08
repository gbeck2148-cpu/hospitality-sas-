import { useCallback, useEffect, useState } from 'react';
import { Check, Plus, RefreshCw } from 'lucide-react';
import {
  customersApi,
  financeApi,
  suppliersApi,
  type CustomerDto,
  type FinanceAccountDto,
  type FinanceBankAccountDto,
  type FinanceBankReconciliationDto,
  type FinanceInvoiceDto,
  type FinanceSettingsDto,
  type ApAgingLineDto,
  type ApControlBalanceDto,
  type ApControlReconciliationDto,
  type ControlReconciliationPreviewDto,
  type ControlReconciliationDto,
  type ApMatchExceptionDto,
  type PurchaseOrderDto,
  type SupplierDto,
  type SupplierBeneficiaryDto,
  type SupplierPaymentRunDto,
  type VenueDto,
} from '../../lib/services';
import { EmptyState, LoadingSpinner } from '../../components/shared';

type Props = {
  accounts: FinanceAccountDto[];
  currencies: { code: string; name: string; minorUnits: string }[];
  settings: FinanceSettingsDto | null;
  venues: VenueDto[];
  selectedVenueId: string;
};

type InvoiceForm = {
  partyId: string;
  invoiceNumber: string;
  invoiceDate: string;
  currencyCode: string;
  subtotal: string;
  tax: string;
  subledgerAccountId: string;
  operationAccountId: string;
  taxAccountId: string;
  dueDate: string;
  memo: string;
};

type SettlementForm = {
  bankAccountId: string;
  invoiceAmount: string;
  amount: string;
  transactionDate: string;
  paymentMethod: string;
  reference: string;
};

type ReconciliationForm = {
  bankAccountId: string;
  statementFrom: string;
  statementTo: string;
  openingBalance: string;
  closingBalance: string;
};

type StatementTransactionForm = {
  transactionDate: string;
  description: string;
  amount: string;
  externalReference: string;
};

function localDate() {
  const date = new Date();
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
}

const emptyInvoiceForm = (currencyCode: string): InvoiceForm => ({
  partyId: '',
  invoiceNumber: '',
  invoiceDate: localDate(),
  currencyCode,
  subtotal: '',
  tax: '0',
  subledgerAccountId: '',
  operationAccountId: '',
  taxAccountId: '',
  dueDate: '',
  memo: '',
});

const emptySettlement = (): SettlementForm => ({
  bankAccountId: '',
  invoiceAmount: '',
  amount: '',
  transactionDate: localDate(),
  paymentMethod: '',
  reference: '',
});

export function FinanceWorkflows({ accounts, currencies, settings, venues, selectedVenueId }: Props) {
  const defaultCurrencyCode = settings?.baseCurrencyCode ?? '';
  const [section, setSection] = useState<'ar' | 'ap' | 'bank'>('ar');
  const [apPanel, setApPanel] = useState<'invoices' | 'payments' | 'reconciliation' | 'exceptions'>('invoices');
  const [customers, setCustomers] = useState<CustomerDto[]>([]);
  const [suppliers, setSuppliers] = useState<SupplierDto[]>([]);
  const [supplierBeneficiaries, setSupplierBeneficiaries] = useState<SupplierBeneficiaryDto[]>([]);
  const [purchaseOrders, setPurchaseOrders] = useState<PurchaseOrderDto[]>([]);
  const [selectedApPurchaseOrderId, setSelectedApPurchaseOrderId] = useState('');
  const [arInvoices, setArInvoices] = useState<FinanceInvoiceDto[]>([]);
  const [apInvoices, setApInvoices] = useState<FinanceInvoiceDto[]>([]);
  const [apAgeing, setApAgeing] = useState<ApAgingLineDto[]>([]);
  const [apControlBalances, setApControlBalances] = useState<ApControlBalanceDto[]>([]);
  const [apMatchExceptions, setApMatchExceptions] = useState<ApMatchExceptionDto[]>([]);
  const [paymentRuns, setPaymentRuns] = useState<SupplierPaymentRunDto[]>([]);
  const [selectedApReconciliationId, setSelectedApReconciliationId] = useState<string | null>(null);
  const [selectedApReconciliation, setSelectedApReconciliation] = useState<ApControlReconciliationDto | null>(null);
  const [apStatementSupplierId, setApStatementSupplierId] = useState('');
  const [apStatement, setApStatement] = useState<Awaited<ReturnType<typeof financeApi.apSupplierStatement>> | null>(null);
  const [matchExceptionReasons, setMatchExceptionReasons] = useState<Record<string, string>>({});
  const [reconcileTransactionIds, setReconcileTransactionIds] = useState<Record<string, string>>({});
  const [paymentRunForm, setPaymentRunForm] = useState({
    lines: [{ invoiceId: '', amount: '', beneficiaryId: '' }],
    bankAccountId: '', paymentDate: localDate(),
  });
  const [apReconciliationDate, setApReconciliationDate] = useState(localDate());
  const [controlReconciliationType, setControlReconciliationType] = useState('AR');
  const [controlReconciliationDate, setControlReconciliationDate] = useState(localDate());
  const [controlReconciliationPreview, setControlReconciliationPreview] = useState<ControlReconciliationPreviewDto | null>(null);
  const [selectedControlReconciliation, setSelectedControlReconciliation] = useState<ControlReconciliationDto | null>(null);
  const [controlSignoffNote, setControlSignoffNote] = useState('');
  const [supplierAdvances, setSupplierAdvances] = useState<Awaited<ReturnType<typeof financeApi.supplierAdvances>>>([]);
  const [advanceApplications, setAdvanceApplications] = useState<Awaited<ReturnType<typeof financeApi.supplierAdvanceApplications>>>([]);
  const [advanceForm, setAdvanceForm] = useState({
    supplierId: '', beneficiaryId: '', amount: '', bankAccountId: '', paymentDate: localDate(),
  });
  const [advanceApplicationForm, setAdvanceApplicationForm] = useState({
    advanceId: '', invoiceId: '', amount: '', applicationDate: localDate(),
  });
  const [bankAccounts, setBankAccounts] = useState<FinanceBankAccountDto[]>([]);
  const [reconciliations, setReconciliations] = useState<FinanceBankReconciliationDto[]>([]);
  const [selectedReconciliation, setSelectedReconciliation] = useState<FinanceBankReconciliationDto | null>(null);
  const [selectedReconciliationId, setSelectedReconciliationId] = useState<string | null>(null);
  const [matchOptions, setMatchOptions] = useState<Record<string, {
    id: string; journalDate: string; description: string | null; code: string; name: string;
    debit: number; credit: number; transactionCurrencyCode: string | null; transactionAmount: number | null;
  }[]>>({});
  const [selectedMatches, setSelectedMatches] = useState<Record<string, string>>({});
  const [arForm, setArForm] = useState<InvoiceForm>(emptyInvoiceForm(defaultCurrencyCode));
  const [apForm, setApForm] = useState<InvoiceForm>(emptyInvoiceForm(defaultCurrencyCode));
  const [editingApDraftId, setEditingApDraftId] = useState<string | null>(null);
  const [settlementForm, setSettlementForm] = useState<SettlementForm>(emptySettlement());
  const [settlementInvoiceId, setSettlementInvoiceId] = useState<string | null>(null);
  const [settlementType, setSettlementType] = useState<'ar' | 'ap'>('ar');
  const [bankAccountForm, setBankAccountForm] = useState({
    name: '', glAccountId: '', accountNumberMask: '', currencyCode: defaultCurrencyCode,
    openingBalance: '0',
  });
  const [reconciliationForm, setReconciliationForm] = useState<ReconciliationForm>({
    bankAccountId: '', statementFrom: '', statementTo: '', openingBalance: '', closingBalance: '',
  });
  const [statementForm, setStatementForm] = useState<StatementTransactionForm>({
    transactionDate: localDate(), description: '', amount: '', externalReference: '',
  });
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const load = useCallback(async () => {
    setError(null);
    try {
      const [
        customerPage, supplierPage, purchaseOrderPage, arRows, apRows, bankRows, reconciliationRows,
        beneficiaryRows, ageingResult, controlBalanceResult, exceptionRows, runRows, advanceRows, applicationRows,
      ] = await Promise.all([
        customersApi.list({ page: 1, pageSize: 100 }),
        suppliersApi.listSuppliers(true, { page: 1, pageSize: 100 }),
        suppliersApi.listPurchaseOrders({ status: 'Received', page: 1, pageSize: 100 }),
        financeApi.arInvoices(),
        financeApi.apInvoices(),
        financeApi.bankAccounts(),
        financeApi.bankReconciliations(),
        suppliersApi.beneficiaries(),
        financeApi.apAgeing(localDate()),
        financeApi.apControlBalances(localDate()),
        financeApi.apMatchExceptions('Open'),
        financeApi.supplierPaymentRuns(),
        financeApi.supplierAdvances(),
        financeApi.supplierAdvanceApplications(),
      ]);
      setCustomers(customerPage.items);
      setSuppliers(supplierPage.items);
      setPurchaseOrders(purchaseOrderPage.items);
      setSupplierBeneficiaries(beneficiaryRows);
      setArInvoices(arRows);
      setApInvoices(apRows);
      setApAgeing(ageingResult.suppliers);
      setApControlBalances(controlBalanceResult.accounts);
      setApMatchExceptions(exceptionRows);
      setPaymentRuns(runRows);
      setSupplierAdvances(advanceRows);
      setAdvanceApplications(applicationRows);
      setBankAccounts(bankRows);
      setReconciliations(reconciliationRows);
      if (selectedReconciliationId) {
        const detail = await financeApi.bankReconciliation(selectedReconciliationId);
        setSelectedReconciliation(detail);
      }
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'Finance workflows could not be loaded.');
    } finally {
      setLoading(false);
    }
  }, [selectedReconciliationId]);

  useEffect(() => {
    if (!selectedApReconciliationId) {
      setSelectedApReconciliation(null);
      return;
    }
    void financeApi.apReconciliation(selectedApReconciliationId)
      .then(setSelectedApReconciliation)
      .catch(caught => setError(caught instanceof Error ? caught.message : 'AP reconciliation could not be loaded.'));
  }, [selectedApReconciliationId]);

  useEffect(() => {
    if (!apStatementSupplierId) {
      setApStatement(null);
      return;
    }
    void financeApi.apSupplierStatement(apStatementSupplierId)
      .then(setApStatement)
      .catch(caught => setError(caught instanceof Error ? caught.message : 'Supplier statement could not be loaded.'));
  }, [apStatementSupplierId]);

  useEffect(() => { void load(); }, [load]);

  useEffect(() => {
    if (!defaultCurrencyCode) return;
    setArForm(form => ({ ...form, currencyCode: form.currencyCode || defaultCurrencyCode }));
    setApForm(form => ({ ...form, currencyCode: form.currencyCode || defaultCurrencyCode }));
    setBankAccountForm(form => ({ ...form, currencyCode: form.currencyCode || defaultCurrencyCode }));
  }, [defaultCurrencyCode]);

  useEffect(() => {
    if (selectedApPurchaseOrderId &&
        !purchaseOrders.some(order =>
          order.id === selectedApPurchaseOrderId &&
          (!selectedVenueId || order.venueId === selectedVenueId))) {
      setSelectedApPurchaseOrderId('');
      setApForm(form => ({ ...form, operationAccountId: '' }));
    }
  }, [purchaseOrders, selectedVenueId, selectedApPurchaseOrderId]);

  const runAction = async (action: () => Promise<unknown>, message: string) => {
    setSaving(true);
    setError(null);
    setNotice(null);
    try {
      await action();
      setNotice(message);
      await load();
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'Finance operation failed.');
    } finally {
      setSaving(false);
    }
  };

  const activeBankAccounts = bankAccounts.filter(account => account.isActive);
  const availablePurchaseOrders = purchaseOrders.filter(order =>
    !selectedVenueId || order.venueId === selectedVenueId);
  const availableAccounts = accounts.filter(account =>
    account.isActive && (account.venueId === null || account.venueId === selectedVenueId));
  const accountsOfType = (type: string) => availableAccounts.filter(account => account.accountType === type);

  const createInvoice = (type: 'ar' | 'ap') => runAction(async () => {
    const form = type === 'ar' ? arForm : apForm;
    if (!form.currencyCode) throw new Error('Select a supported currency before creating the invoice.');
    const linkedPurchaseOrder = type === 'ap'
      ? availablePurchaseOrders.find(order => order.id === selectedApPurchaseOrderId)
      : undefined;
    if (type === 'ap' && selectedApPurchaseOrderId && !linkedPurchaseOrder)
      throw new Error('The selected purchase order is no longer available. Refresh and select it again.');
    const data = {
      idempotencyKey: crypto.randomUUID(),
      partyId: form.partyId,
      venueId: linkedPurchaseOrder?.venueId ?? (selectedVenueId || null),
      invoiceNumber: form.invoiceNumber.trim(),
      currencyCode: form.currencyCode,
      invoiceDate: form.invoiceDate,
      subtotal: Number(form.subtotal),
      tax: Number(form.tax || 0),
      subledgerAccountId: form.subledgerAccountId || null,
      operationAccountId: form.operationAccountId,
      taxAccountId: form.taxAccountId || null,
      dueDate: form.dueDate || null,
      memo: form.memo.trim() || null,
    };
    if (type === 'ar') {
      await financeApi.createArInvoice({
        idempotencyKey: data.idempotencyKey, customerId: data.partyId, venueId: data.venueId,
        invoiceNumber: data.invoiceNumber, currencyCode: data.currencyCode, invoiceDate: data.invoiceDate,
        subtotal: data.subtotal, tax: data.tax, receivableAccountId: data.subledgerAccountId,
        revenueAccountId: data.operationAccountId, taxAccountId: data.taxAccountId,
        dueDate: data.dueDate, memo: data.memo,
      });
      setArForm(emptyInvoiceForm(defaultCurrencyCode));
    } else {
      const payload = {
        supplierId: data.partyId, venueId: data.venueId,
        invoiceNumber: data.invoiceNumber, currencyCode: data.currencyCode, invoiceDate: data.invoiceDate,
        subtotal: data.subtotal, tax: data.tax, payableAccountId: data.subledgerAccountId,
        expenseAccountId: data.operationAccountId, taxAccountId: data.taxAccountId,
        dueDate: data.dueDate, memo: data.memo, purchaseOrderId: linkedPurchaseOrder?.id ?? null,
      };
      if (editingApDraftId) {
        await financeApi.updateDraftApInvoice(editingApDraftId, payload);
        setEditingApDraftId(null);
      } else {
        await financeApi.createApInvoice({ idempotencyKey: data.idempotencyKey, ...payload });
      }
      setApForm(emptyInvoiceForm(defaultCurrencyCode));
      setSelectedApPurchaseOrderId('');
    }
  }, `${type === 'ar' ? 'AR invoice posted.' : editingApDraftId ? 'Draft AP invoice updated.' : 'AP invoice posted.'}`);

  const editApDraft = (invoice: FinanceInvoiceDto) => runAction(async () => {
    const detail = await financeApi.apInvoice(invoice.id);
    setEditingApDraftId(invoice.id);
    setSelectedApPurchaseOrderId(detail.purchaseOrderId ?? '');
    setApForm({
      partyId: detail.supplierId ?? '',
      invoiceNumber: detail.invoiceNumber ?? '',
      currencyCode: detail.currencyCode ?? defaultCurrencyCode,
      invoiceDate: detail.invoiceDate ?? localDate(),
      subtotal: String(detail.subtotal ?? ''),
      tax: String(detail.tax ?? 0),
      subledgerAccountId: detail.payableAccountId ?? '',
      operationAccountId: detail.expenseAccountId ?? '',
      taxAccountId: detail.taxAccountId ?? '',
      dueDate: detail.dueDate ?? '',
      memo: '',
    });
  }, 'Draft AP invoice loaded for editing.');

  const postApDraft = (invoice: FinanceInvoiceDto) => runAction(async () => {
    await financeApi.postDraftApInvoice(invoice.id);
    if (editingApDraftId === invoice.id) {
      setEditingApDraftId(null);
      setApForm(emptyInvoiceForm(defaultCurrencyCode));
      setSelectedApPurchaseOrderId('');
    }
  }, 'Draft AP invoice posted.');

  const settleInvoice = () => {
    if (!settlementInvoiceId) return;
    return runAction(async () => {
      const data = {
        idempotencyKey: crypto.randomUUID(),
        bankAccountId: settlementForm.bankAccountId,
        invoiceAmount: Number(settlementForm.invoiceAmount),
        amount: Number(settlementForm.amount),
        transactionDate: settlementForm.transactionDate,
        paymentMethod: settlementForm.paymentMethod.trim() || null,
        reference: settlementForm.reference.trim() || null,
      };
      if (settlementType === 'ar')
        await financeApi.receiveArPayment(settlementInvoiceId, data);
      else
        await financeApi.payApInvoice(settlementInvoiceId, data);
      setSettlementInvoiceId(null);
      setSettlementForm(emptySettlement());
    }, settlementType === 'ar' ? 'Customer receipt posted.' : 'Supplier payment posted.');
  };

  const createSupplierPaymentRun = () => runAction(async () => {
    const items = paymentRunForm.lines.map(line => {
      const invoice = apInvoices.find(item => item.id === line.invoiceId);
      const supplierId = invoice?.supplierId;
      if (!invoice || !supplierId || !invoice.venueId)
        throw new Error('Choose an open supplier invoice with a venue for each payment.');
      const amount = Number(line.amount);
      if (!Number.isFinite(amount) || amount <= 0 || amount > invoice.balance)
        throw new Error('Each payment must be positive and no greater than its invoice balance.');
      const beneficiary = supplierBeneficiaries.find(item =>
        item.id === line.beneficiaryId &&
        item.supplierId === supplierId &&
        item.currencyCode === invoice.currencyCode);
      if (!beneficiary)
        throw new Error('Choose an approved beneficiary for each supplier and invoice currency.');
      return { invoice, supplierId, beneficiary, amount };
    });
    if (items.length === 0 || paymentRunForm.lines.some(line => !line.invoiceId))
      throw new Error('Choose at least one open supplier invoice.');
    if (new Set(items.map(item => item.invoice.id)).size !== items.length)
      throw new Error('An invoice can only appear once in a payment run.');
    const firstItem = items[0];
    if (!firstItem) throw new Error('Choose at least one open supplier invoice.');
    const invoice = firstItem.invoice;
    const venueId = invoice.venueId;
    if (!venueId || items.some(item => item.invoice.venueId !== venueId || item.invoice.currencyCode !== invoice.currencyCode))
      throw new Error('All invoices in a payment run must share the same venue and currency.');
    const bank = activeBankAccounts.find(item => item.id === paymentRunForm.bankAccountId);
    if (!bank || bank.currencyCode !== invoice.currencyCode)
      throw new Error('Choose an active bank account in the invoice currency.');
    await financeApi.createSupplierPaymentRun({
      idempotencyKey: crypto.randomUUID(),
      bankAccountId: bank.id,
      venueId,
      currencyCode: invoice.currencyCode,
      paymentDate: paymentRunForm.paymentDate,
      items: items.map(({ invoice: selectedInvoice, supplierId, beneficiary, amount }) => ({
        supplierId,
        beneficiaryId: beneficiary.id,
        amount,
        invoiceId: selectedInvoice.id,
        isAdvance: false,
      })),
    });
    setPaymentRunForm({
      lines: [{ invoiceId: '', amount: '', beneficiaryId: '' }],
      bankAccountId: '', paymentDate: localDate(),
    });
  }, 'Supplier payment run created. A different user must approve and release it.');

  const createSupplierAdvance = () => runAction(async () => {
    const supplier = suppliers.find(item => item.id === advanceForm.supplierId);
    if (!supplier || !advanceForm.beneficiaryId || !advanceForm.bankAccountId ||
        !selectedVenueId || Number(advanceForm.amount) <= 0)
      throw new Error('Choose a supplier, approved beneficiary, venue, bank account, and positive advance amount.');
    const beneficiary = supplierBeneficiaries.find(item =>
      item.id === advanceForm.beneficiaryId &&
      item.supplierId === supplier.id &&
      item.currencyCode === defaultCurrencyCode);
    if (!beneficiary)
      throw new Error('Choose an approved beneficiary in the tenant base currency.');
    await financeApi.createSupplierPaymentRun({
      idempotencyKey: crypto.randomUUID(),
      bankAccountId: advanceForm.bankAccountId,
      venueId: selectedVenueId,
      currencyCode: defaultCurrencyCode,
      paymentDate: advanceForm.paymentDate,
      items: [{
        supplierId: supplier.id,
        beneficiaryId: beneficiary.id,
        amount: Number(advanceForm.amount),
        invoiceId: null,
        isAdvance: true,
      }],
    });
    setAdvanceForm({ supplierId: '', beneficiaryId: '', amount: '', bankAccountId: '', paymentDate: localDate() });
  }, 'Supplier advance payment run created. Approval, release, and provider confirmation are required.');

  const applySupplierAdvance = () => runAction(async () => {
    if (!advanceApplicationForm.advanceId || !advanceApplicationForm.invoiceId ||
        Number(advanceApplicationForm.amount) <= 0)
      throw new Error('Choose an advance, open invoice, and positive application amount.');
    await financeApi.applySupplierAdvance({
      idempotencyKey: crypto.randomUUID(),
      advanceId: advanceApplicationForm.advanceId,
      invoiceId: advanceApplicationForm.invoiceId,
      amount: Number(advanceApplicationForm.amount),
      applicationDate: advanceApplicationForm.applicationDate,
    });
    setAdvanceApplicationForm({ advanceId: '', invoiceId: '', amount: '', applicationDate: localDate() });
  }, 'Supplier advance applied to AP invoice.');

  const createApReconciliation = () => runAction(async () => {
    const result = await financeApi.createApReconciliation(apReconciliationDate);
    setSelectedApReconciliationId(result.id);
  }, 'AP control-account reconciliation prepared.');

  const previewControlReconciliation = () => runAction(async () => {
    const preview = await financeApi.previewControlReconciliation(
      controlReconciliationType,
      controlReconciliationDate,
      selectedVenueId || undefined,
    );
    setControlReconciliationPreview(preview);
  }, 'Native subledger reconciliation preview refreshed.');

  const createControlReconciliation = () => runAction(async () => {
    const result = await financeApi.createControlReconciliation(
      controlReconciliationType,
      controlReconciliationDate,
      selectedVenueId || undefined,
    );
    setSelectedControlReconciliation(await financeApi.controlReconciliation(result.id));
  }, 'Native subledger control-account reconciliation prepared.');

  const resolveMatchException = (id: string) => {
    const reason = matchExceptionReasons[id]?.trim();
    if (!reason) {
      setError('Enter an approval reason before resolving the match exception.');
      return;
    }
    return runAction(() => financeApi.resolveApMatchException(id, reason), 'Match exception resolved.');
  };

  const createBankAccount = () => runAction(async () => {
    if (!bankAccountForm.currencyCode) throw new Error('Select a supported currency before creating the bank account.');
    await financeApi.createBankAccount({
      venueId: selectedVenueId || null,
      glAccountId: bankAccountForm.glAccountId,
      name: bankAccountForm.name.trim(),
      accountNumberMask: bankAccountForm.accountNumberMask.trim() || null,
      currencyCode: bankAccountForm.currencyCode,
      openingBalance: Number(bankAccountForm.openingBalance),
    });
    setBankAccountForm({
      name: '', glAccountId: '', accountNumberMask: '',
      currencyCode: defaultCurrencyCode, openingBalance: '0',
    });
  }, 'Bank account created.');

  const createReconciliation = () => runAction(async () => {
    const result = await financeApi.createBankReconciliation({
      bankAccountId: reconciliationForm.bankAccountId,
      statementFrom: reconciliationForm.statementFrom,
      statementTo: reconciliationForm.statementTo,
      openingBalance: Number(reconciliationForm.openingBalance),
      closingBalance: Number(reconciliationForm.closingBalance),
    });
    const detail = await financeApi.bankReconciliation(result.id);
    setSelectedReconciliationId(result.id);
    setSelectedReconciliation(detail);
    setStatementForm({ transactionDate: detail.statementFrom, description: '', amount: '', externalReference: '' });
    setReconciliationForm({
      bankAccountId: '', statementFrom: '', statementTo: '', openingBalance: '', closingBalance: '',
    });
  }, 'Bank reconciliation created.');

  const importTransaction = () => {
    if (!selectedReconciliation) return;
    return runAction(async () => {
      await financeApi.importBankTransaction(selectedReconciliation.id, {
        idempotencyKey: crypto.randomUUID(),
        transactionDate: statementForm.transactionDate,
        description: statementForm.description.trim() || null,
        amount: Number(statementForm.amount),
        externalReference: statementForm.externalReference.trim() || null,
      });
      setStatementForm(form => ({ ...form, description: '', amount: '', externalReference: '' }));
    }, 'Statement transaction imported.');
  };

  const loadMatchOptions = async (transactionId: string) => {
    setError(null);
    try {
      const options = await financeApi.bankTransactionMatchOptions(transactionId);
      setMatchOptions(current => ({ ...current, [transactionId]: options }));
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'Matching journal lines could not be loaded.');
    }
  };

  const matchTransaction = (transactionId: string) => {
    const journalLineId = selectedMatches[transactionId];
    if (!journalLineId) return;
    return runAction(
      () => financeApi.matchBankTransaction(transactionId, journalLineId),
      'Bank transaction matched.',
    );
  };

  const selectReconciliation = async (id: string) => {
    setError(null);
    try {
      setSelectedReconciliationId(id);
      setSelectedReconciliation(await financeApi.bankReconciliation(id));
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'Bank reconciliation could not be loaded.');
    }
  };

  const sectionTabs: { id: typeof section; label: string }[] = [
    { id: 'ar', label: 'Accounts receivable' },
    { id: 'ap', label: 'Accounts payable' },
    { id: 'bank', label: 'Bank reconciliation' },
  ];

  if (loading) return <LoadingSpinner message="Loading AR, AP, and bank workflows..." />;

  return (
    <section className="space-y-5">
      {error && <div role="alert" className="rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-700">{error}</div>}
      {notice && <div role="status" className="rounded-lg border border-green-200 bg-green-50 p-3 text-sm text-green-700">{notice}</div>}
      <nav className="flex flex-wrap gap-2">
        {sectionTabs.map(item => (
          <button key={item.id} type="button" onClick={() => setSection(item.id)}
            className={`rounded-lg px-3 py-2 text-sm font-medium ${section === item.id ? 'bg-gray-900 text-white' : 'bg-gray-100 text-gray-700 hover:bg-gray-200'}`}>
            {item.label}
          </button>
        ))}
        <button type="button" className="btn-secondary ml-auto" disabled={saving} onClick={() => void load()}>
          <RefreshCw size={15} className="mr-1 inline" />Refresh
        </button>
      </nav>

      {section === 'ar' && (
        <div className="space-y-5">
          <InvoiceEditor
            type="ar" form={arForm} onChange={setArForm} onSubmit={() => createInvoice('ar')}
            parties={customers.map(customer => ({ id: customer.id, name: `${customer.firstName} ${customer.lastName}` }))}
            accounts={availableAccounts} currencies={currencies} venues={venues} selectedVenueId={selectedVenueId}
            basis={settings?.accountingBasis ?? 'Accrual'} saving={saving}
          />
          <InvoiceTable
            type="ar" invoices={arInvoices}
            parties={customers.map(customer => ({ id: customer.id, name: `${customer.firstName} ${customer.lastName}` }))}
            saving={saving} onSettle={invoice => {
              setSettlementInvoiceId(invoice.id);
              setSettlementType('ar');
              setSettlementForm({ ...emptySettlement(), invoiceAmount: String(invoice.balance) });
            }}
          />
          {settlementType === 'ar' && settlementInvoiceId && (
            <SettlementEditor invoice={arInvoices.find(item => item.id === settlementInvoiceId)!}
              bankAccounts={activeBankAccounts} form={settlementForm} onChange={setSettlementForm}
              onSubmit={settleInvoice} saving={saving} />
          )}
        </div>
      )}

      {section === 'ap' && (
        <div className="space-y-5">
          <nav className="flex flex-wrap gap-2" aria-label="Accounts payable workflows">
            {([
              ['invoices', 'Invoices'],
              ['payments', 'Payment runs'],
              ['reconciliation', 'Ageing & reconciliation'],
              ['exceptions', 'Match exceptions'],
            ] as const).map(([id, label]) => (
              <button key={id} type="button" aria-pressed={apPanel === id} onClick={() => setApPanel(id)}
                className={`rounded-lg px-3 py-2 text-sm font-medium ${apPanel === id ? 'bg-gray-900 text-white' : 'bg-gray-100 text-gray-700 hover:bg-gray-200'}`}>
                {label}
              </button>
            ))}
          </nav>

          {apPanel === 'invoices' && <div className="space-y-5">
          {editingApDraftId && (
            <div className="rounded-lg border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-800">
              Editing draft AP invoice. Assign GL accounts, review totals, then save draft or post it from the table.
              <button className="ml-3 font-medium underline" onClick={() => { setEditingApDraftId(null); setApForm(emptyInvoiceForm(defaultCurrencyCode)); setSelectedApPurchaseOrderId(''); }}>Cancel edit</button>
            </div>
          )}
          <InvoiceEditor
            type="ap" form={apForm}
            onChange={form => {
              const supplierChanged = form.partyId !== apForm.partyId;
              if (supplierChanged) {
                setSelectedApPurchaseOrderId('');
              }
              setApForm(supplierChanged ? { ...form, operationAccountId: '' } : form);
            }}
            onSubmit={() => createInvoice('ap')}
            parties={suppliers.map(supplier => ({ id: supplier.id, name: supplier.name }))}
            accounts={availableAccounts} currencies={currencies} venues={venues} selectedVenueId={selectedVenueId}
            basis={settings?.accountingBasis ?? 'Accrual'} saving={saving}
            purchaseOrders={availablePurchaseOrders}
            purchaseOrderId={selectedApPurchaseOrderId}
            onPurchaseOrderChange={id => {
              setSelectedApPurchaseOrderId(id);
              const purchaseOrder = availablePurchaseOrders.find(order => order.id === id);
              setApForm(form => ({
                ...form,
                partyId: purchaseOrder?.supplierId ?? form.partyId,
                subtotal: purchaseOrder ? String(purchaseOrder.totalCost) : form.subtotal,
                currencyCode: purchaseOrder
                  ? settings?.baseCurrencyCode ?? form.currencyCode
                  : form.currencyCode,
                operationAccountId: '',
              }));
            }}
            title={editingApDraftId ? 'Edit draft AP invoice' : undefined}
            submitLabel={editingApDraftId ? 'Save draft AP' : undefined}
          />
          <InvoiceTable
            type="ap" invoices={apInvoices}
            parties={suppliers.map(supplier => ({ id: supplier.id, name: supplier.name }))}
            saving={saving}
            onEditDraft={invoice => { void editApDraft(invoice); }}
            onPostDraft={invoice => { void postApDraft(invoice); }}
          />
          </div>}

          {apPanel === 'payments' && <div className="space-y-5">
            <div className="card space-y-4 p-5">
              <div>
                <h2 className="font-semibold">Create supplier payment run</h2>
                <p className="text-sm text-gray-500">Combine due invoices for one venue and currency. Payouts use the tenant’s configured provider; the creator cannot approve, release, or reconcile this run.</p>
              </div>
              <div className="space-y-3">
                {paymentRunForm.lines.map((line, index) => {
                  const firstInvoice = apInvoices.find(item => item.id === paymentRunForm.lines[0]?.invoiceId);
                  const invoice = apInvoices.find(item => item.id === line.invoiceId);
                  const openInvoices = apInvoices.filter(candidate =>
                    candidate.balance > 0 &&
                    ['Open', 'Partial'].includes(candidate.status) &&
                    candidate.supplierId &&
                    (!firstInvoice || (candidate.venueId === firstInvoice.venueId && candidate.currencyCode === firstInvoice.currencyCode)) &&
                    !paymentRunForm.lines.some((other, otherIndex) => otherIndex !== index && other.invoiceId === candidate.id));
                  return (
                    <div className="grid gap-3 md:grid-cols-4" key={index}>
                      <select className="input-field" aria-label={`Invoice to pay ${index + 1}`} value={line.invoiceId}
                        onChange={event => {
                          const selectedInvoice = apInvoices.find(item => item.id === event.target.value);
                          setPaymentRunForm(form => ({
                            ...form,
                            bankAccountId: index === 0 ? '' : form.bankAccountId,
                            lines: form.lines.map((current, currentIndex) => currentIndex === index
                              ? { invoiceId: event.target.value, amount: selectedInvoice ? String(selectedInvoice.balance) : '', beneficiaryId: '' }
                              : current),
                          }));
                        }}>
                        <option value="">Select open AP invoice</option>
                        {openInvoices.map(candidate => (
                          <option key={candidate.id} value={candidate.id}>
                            {candidate.invoiceNumber ?? candidate.id.slice(0, 8)} · {suppliers.find(item => item.id === candidate.supplierId)?.name ?? 'Supplier'} · {candidate.balance.toFixed(2)} {candidate.currencyCode}
                          </option>
                        ))}
                      </select>
                      <input className="input-field" type="number" min="0.0001" step="0.0001" aria-label={`Payment amount ${index + 1}`}
                        placeholder="Payment amount" value={line.amount}
                        onChange={event => setPaymentRunForm(form => ({
                          ...form,
                          lines: form.lines.map((current, currentIndex) => currentIndex === index ? { ...current, amount: event.target.value } : current),
                        }))} />
                      <select className="input-field" aria-label={`Approved supplier beneficiary ${index + 1}`} value={line.beneficiaryId}
                        onChange={event => setPaymentRunForm(form => ({
                          ...form,
                          lines: form.lines.map((current, currentIndex) => currentIndex === index ? { ...current, beneficiaryId: event.target.value } : current),
                        }))}>
                        <option value="">Approved beneficiary</option>
                        {supplierBeneficiaries.filter(beneficiary =>
                          invoice && beneficiary.supplierId === invoice.supplierId && beneficiary.currencyCode === invoice.currencyCode)
                          .map(beneficiary => <option key={beneficiary.id} value={beneficiary.id}>{beneficiary.label} · {beneficiary.accountNumberMasked}</option>)}
                      </select>
                      {paymentRunForm.lines.length > 1 && <button className="btn-secondary" type="button" onClick={() => setPaymentRunForm(form => ({
                        ...form,
                        lines: form.lines.filter((_, currentIndex) => currentIndex !== index),
                      }))}>Remove</button>}
                    </div>
                  );
                })}
                <button className="text-sm text-brand-700 hover:text-brand-800" type="button" onClick={() => setPaymentRunForm(form => ({
                  ...form,
                  lines: [...form.lines, { invoiceId: '', amount: '', beneficiaryId: '' }],
                }))}>+ Add invoice</button>
              </div>
              <div className="grid gap-3 md:grid-cols-2">
                <select className="input-field" aria-label="Payout bank account" value={paymentRunForm.bankAccountId}
                  onChange={event => setPaymentRunForm(form => ({ ...form, bankAccountId: event.target.value }))}>
                  <option value="">Bank account</option>
                  {activeBankAccounts.filter(account => {
                    const invoice = apInvoices.find(item => item.id === paymentRunForm.lines[0]?.invoiceId);
                    return !invoice || account.currencyCode === invoice.currencyCode;
                  }).map(account => <option key={account.id} value={account.id}>{account.name} · {account.currencyCode}</option>)}
                </select>
                <input className="input-field" type="date" aria-label="Payment date" value={paymentRunForm.paymentDate}
                  onChange={event => setPaymentRunForm(form => ({ ...form, paymentDate: event.target.value }))} />
              </div>
              <button className="btn-primary" disabled={saving || !paymentRunForm.bankAccountId || paymentRunForm.lines.some(line => !line.invoiceId || !line.beneficiaryId || Number(line.amount) <= 0)}
                onClick={createSupplierPaymentRun}>Create payment run</button>
            </div>

            <div className="card space-y-4 p-5">
              <div><h2 className="font-semibold">Supplier advances</h2><p className="text-sm text-gray-500">Create a base-currency prepayment through the configured supplier payout path, then apply it to an open invoice.</p></div>
              <div className="grid gap-3 md:grid-cols-5">
                <select className="input-field" aria-label="Advance supplier" value={advanceForm.supplierId}
                  onChange={event => setAdvanceForm(form => ({ ...form, supplierId: event.target.value, beneficiaryId: '' }))}>
                  <option value="">Supplier</option>{suppliers.map(supplier => <option key={supplier.id} value={supplier.id}>{supplier.name}</option>)}
                </select>
                <select className="input-field" aria-label="Advance beneficiary" value={advanceForm.beneficiaryId}
                  onChange={event => setAdvanceForm(form => ({ ...form, beneficiaryId: event.target.value }))}>
                  <option value="">Approved beneficiary</option>{supplierBeneficiaries.filter(item =>
                    item.supplierId === advanceForm.supplierId && item.currencyCode === defaultCurrencyCode)
                    .map(item => <option key={item.id} value={item.id}>{item.label} · {item.accountNumberMasked}</option>)}
                </select>
                <input className="input-field" type="number" min="0.0001" step="0.0001" aria-label="Advance amount" placeholder="Amount"
                  value={advanceForm.amount} onChange={event => setAdvanceForm(form => ({ ...form, amount: event.target.value }))} />
                <select className="input-field" aria-label="Advance bank account" value={advanceForm.bankAccountId}
                  onChange={event => setAdvanceForm(form => ({ ...form, bankAccountId: event.target.value }))}>
                  <option value="">Bank account</option>{activeBankAccounts.filter(item => item.currencyCode === defaultCurrencyCode)
                    .map(item => <option key={item.id} value={item.id}>{item.name}</option>)}
                </select>
                <input className="input-field" type="date" aria-label="Advance payment date" value={advanceForm.paymentDate}
                  onChange={event => setAdvanceForm(form => ({ ...form, paymentDate: event.target.value }))} />
              </div>
              <button className="btn-primary" disabled={saving} onClick={createSupplierAdvance}>Create advance payment run</button>

              {supplierAdvances.length > 0 && (
                <div className="grid gap-3 md:grid-cols-2">
                  <div>
                    <h3 className="text-sm font-medium">Available advances</h3>
                    <div className="mt-2 space-y-2">{supplierAdvances.filter(item => item.balance > 0).map(item =>
                      <p key={item.id} className="text-sm text-gray-600">
                        {suppliers.find(supplier => supplier.id === item.supplierId)?.name ?? item.supplierId.slice(0, 8)} · {item.balance.toFixed(2)} {item.currencyCode}
                      </p>)}</div>
                  </div>
                  <div className="grid gap-2">
                    <select className="input-field" aria-label="Advance to apply" value={advanceApplicationForm.advanceId}
                      onChange={event => setAdvanceApplicationForm(form => ({ ...form, advanceId: event.target.value }))}>
                      <option value="">Select advance</option>{supplierAdvances.filter(item => item.balance > 0).map(item =>
                        <option key={item.id} value={item.id}>{item.supplierId.slice(0, 8)} · {item.balance.toFixed(2)} {item.currencyCode}</option>)}
                    </select>
                    <select className="input-field" aria-label="Invoice to apply advance" value={advanceApplicationForm.invoiceId}
                      onChange={event => setAdvanceApplicationForm(form => ({ ...form, invoiceId: event.target.value }))}>
                      <option value="">Select open invoice</option>{apInvoices.filter(item => item.balance > 0 && ['Open', 'Partial'].includes(item.status))
                        .map(item => <option key={item.id} value={item.id}>{item.invoiceNumber ?? item.id.slice(0, 8)} · {item.balance.toFixed(2)} {item.currencyCode}</option>)}
                    </select>
                    <input className="input-field" type="number" min="0.0001" step="0.0001" aria-label="Advance application amount" placeholder="Application amount"
                      value={advanceApplicationForm.amount} onChange={event => setAdvanceApplicationForm(form => ({ ...form, amount: event.target.value }))} />
                    <input className="input-field" type="date" aria-label="Advance application date" value={advanceApplicationForm.applicationDate}
                      onChange={event => setAdvanceApplicationForm(form => ({ ...form, applicationDate: event.target.value }))} />
                    <button className="btn-secondary" disabled={saving} onClick={applySupplierAdvance}>Apply advance</button>
                  </div>
                </div>
              )}
              {advanceApplications.length > 0 && (
                <p className="text-xs text-gray-500">{advanceApplications.length} advance application(s) posted.</p>
              )}
            </div>

            <div className="space-y-3">
              <h2 className="font-semibold">Payment runs</h2>
              {paymentRuns.length === 0 ? <EmptyState title="No payment runs" description="Create a run after selecting an open supplier invoice." /> :
                paymentRuns.map(run => (
                  <div key={run.id} className="card space-y-3 p-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div>
                        <h3 className="font-medium">Run {run.id.slice(0, 8)} · {run.paymentDate}</h3>
                        <p className="text-sm text-gray-500">{run.status} · {run.items.length} payment(s) · {run.currencyCode}</p>
                      </div>
                      <div className="flex gap-2">
                        {run.status === 'Draft' && <button className="btn-secondary" disabled={saving} onClick={() => void runAction(
                          () => financeApi.approveSupplierPaymentRun(run.id), 'Payment run approved.',
                        )}>Approve</button>}
                        {run.status === 'Approved' && <button className="btn-primary" disabled={saving} onClick={() => void runAction(
                          () => financeApi.releaseSupplierPaymentRun(run.id), 'Payment run released to the tenant provider.',
                        )}>Release payouts</button>}
                      </div>
                    </div>
                    <div className="overflow-x-auto">
                      <table className="w-full text-left text-sm">
                        <thead className="text-xs uppercase text-gray-500"><tr>
                          <th className="py-2">Supplier</th><th className="py-2">Invoice</th><th className="py-2">Amount</th><th className="py-2">Withholding</th><th className="py-2">Net payout</th><th className="py-2">Status</th><th className="py-2">Action</th>
                        </tr></thead>
                        <tbody className="divide-y divide-gray-100">{run.items.map(item => (
                          <tr key={item.id}>
                            <td className="py-2">{item.supplierName ?? suppliers.find(supplier => supplier.id === item.supplierId)?.name ?? 'Supplier'}</td>
                            <td className="py-2">{item.invoiceNumber ?? 'Advance'}</td>
                            <td className="py-2 tabular-nums">{item.invoiceAmount.toFixed(2)} {item.currencyCode}</td>
                            <td className="py-2 tabular-nums">{item.withholdingAmount.toFixed(2)}</td>
                            <td className="py-2 tabular-nums">{item.netAmount.toFixed(2)}</td>
                            <td className="py-2">{item.status}{item.error && <p className="text-xs text-red-700">{item.error}</p>}</td>
                            <td className="py-2">
                              {item.status === 'Failed' && <button className="text-sm font-medium text-brand-700 hover:underline" disabled={saving}
                                onClick={() => void runAction(() => financeApi.retrySupplierPayment(run.id, item.id), 'Failed payout retry submitted.')}>Retry</button>}
                              {item.status === 'Submitted' && <button className="text-sm font-medium text-brand-700 hover:underline" disabled={saving}
                                onClick={() => void runAction(() => financeApi.refreshSupplierPayment(run.id, item.id), 'Provider status refreshed.')}>Check status</button>}
                              {item.status === 'Confirmed' && selectedReconciliation?.transactions?.some(transaction =>
                                transaction.matchedJournalLineId && transaction.reconciledAt &&
                                selectedReconciliation.bankAccountId === run.bankAccountId) && (
                                <div className="flex min-w-56 gap-2">
                                  <select className="input-field" aria-label={`Matched bank transaction for payment ${item.id}`}
                                    value={reconcileTransactionIds[item.id] ?? ''}
                                    onChange={event => setReconcileTransactionIds(current => ({ ...current, [item.id]: event.target.value }))}>
                                    <option value="">Select matched statement entry</option>
                                    {selectedReconciliation.transactions?.filter(transaction => transaction.matchedJournalLineId && transaction.reconciledAt)
                                      .map(transaction => <option key={transaction.id} value={transaction.id}>{transaction.transactionDate} · {transaction.amount.toFixed(2)} · {transaction.externalReference ?? transaction.description ?? transaction.id.slice(0, 8)}</option>)}
                                  </select>
                                  <button className="text-xs font-medium text-brand-700 disabled:opacity-50" disabled={saving || !reconcileTransactionIds[item.id]}
                                    onClick={() => void runAction(
                                      () => financeApi.reconcileSupplierPayment(run.id, item.id, reconcileTransactionIds[item.id] ?? ''),
                                      'Supplier payment reconciled.',
                                    )}>Reconcile</button>
                                </div>
                              )}
                            </td>
                          </tr>
                        ))}</tbody>
                      </table>
                    </div>
                    {run.approvedByUserId && <p className="text-xs text-gray-500">Approved by {run.approvedByUserId} · released by {run.releasedByUserId ?? '—'}</p>}
                  </div>
                ))}
            </div>
          </div>}

          {apPanel === 'reconciliation' && <div className="space-y-5">
            <div className="card space-y-4 p-5">
              <div className="flex flex-wrap items-end justify-between gap-3">
                <div>
                  <h2 className="font-semibold">Accounts payable ageing</h2>
                  <p className="text-sm text-gray-500">Open supplier balances grouped by days past due.</p>
                </div>
                <select className="input-field" aria-label="Supplier statement" value={apStatementSupplierId}
                  onChange={event => setApStatementSupplierId(event.target.value)}>
                  <option value="">Select supplier statement</option>
                  {suppliers.map(supplier => <option key={supplier.id} value={supplier.id}>{supplier.name}</option>)}
                </select>
              </div>
              <div className="overflow-x-auto">
                <table className="w-full text-left text-sm">
                  <thead className="text-xs uppercase text-gray-500"><tr>
                    <th className="py-2">Supplier</th><th className="py-2">Currency</th><th className="py-2">Current</th><th className="py-2">1–30</th><th className="py-2">31–60</th><th className="py-2">61–90</th><th className="py-2">Over 90</th><th className="py-2">Total</th>
                  </tr></thead>
                  <tbody className="divide-y divide-gray-100">{apAgeing.map(line => (
                    <tr key={`${line.supplierId}-${line.currencyCode}`}>
                      <td className="py-2">{line.supplierName}</td><td className="py-2">{line.currencyCode}</td>
                      <td className="py-2 tabular-nums">{line.current.toFixed(2)}</td><td className="py-2 tabular-nums">{line.days1To30.toFixed(2)}</td>
                      <td className="py-2 tabular-nums">{line.days31To60.toFixed(2)}</td><td className="py-2 tabular-nums">{line.days61To90.toFixed(2)}</td>
                      <td className="py-2 tabular-nums">{line.over90.toFixed(2)}</td><td className="py-2 tabular-nums font-medium">{line.total.toFixed(2)}</td>
                    </tr>
                  ))}</tbody>
                </table>
                {apAgeing.length === 0 && <p className="py-3 text-sm text-gray-500">No open AP balances as of today.</p>}
              </div>
            </div>

            {apStatement && (
              <div className="card space-y-3 p-5">
                <h2 className="font-semibold">Supplier statement · {suppliers.find(item => item.id === apStatementSupplierId)?.name}</h2>
                {apStatement.entries.length === 0 ? <p className="text-sm text-gray-500">No posted movements found for this supplier.</p> : (
                  <div className="overflow-x-auto">
                    <table className="w-full text-left text-sm">
                      <thead className="text-xs uppercase text-gray-500"><tr><th className="py-2">Date</th><th className="py-2">Source</th><th className="py-2">Journal</th><th className="py-2">Document amount</th><th className="py-2">Base amount</th></tr></thead>
                      <tbody className="divide-y divide-gray-100">{apStatement.entries.map(entry => (
                        <tr key={entry.id}><td className="py-2">{entry.postingDate}</td><td className="py-2">{entry.sourceType} · {entry.sourceId.slice(0, 8)}</td>
                          <td className="py-2">{entry.journalEntryId.slice(0, 8)}</td>
                          <td className="py-2 tabular-nums">{entry.signedDocumentAmount.toFixed(2)} {entry.currencyCode}</td>
                          <td className="py-2 tabular-nums">{entry.signedBaseAmount.toFixed(2)}</td></tr>
                      ))}</tbody>
                    </table>
                  </div>
                )}
              </div>
            )}

            <div className="card space-y-4 p-5">
              <div className="flex flex-wrap items-end justify-between gap-3">
                <div><h2 className="font-semibold">AP control-account reconciliation</h2><p className="text-sm text-gray-500">Compare posted supplier subledger movements to GL AP control balances.</p></div>
                <div className="flex gap-2">
                  <input className="input-field" type="date" aria-label="AP reconciliation date" value={apReconciliationDate}
                    onChange={event => setApReconciliationDate(event.target.value)} />
                  <button className="btn-primary" disabled={saving || !apReconciliationDate} onClick={createApReconciliation}>Prepare reconciliation</button>
                </div>
              </div>
              {apControlBalances.length > 0 && (
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-sm">
                    <thead className="text-xs uppercase text-gray-500"><tr><th className="py-2">Account</th><th className="py-2">Subledger</th><th className="py-2">GL</th><th className="py-2">Variance</th></tr></thead>
                    <tbody className="divide-y divide-gray-100">{apControlBalances.map(line => (
                      <tr key={line.accountId}><td className="py-2">{line.accountCode} · {line.accountName}</td>
                        <td className="py-2 tabular-nums">{line.subledgerBalance.toFixed(2)}</td>
                        <td className="py-2 tabular-nums">{line.generalLedgerBalance.toFixed(2)}</td>
                        <td className={`py-2 tabular-nums ${line.variance === 0 ? 'text-green-700' : 'text-red-700'}`}>{line.variance.toFixed(2)}</td></tr>
                    ))}</tbody>
                  </table>
                </div>
              )}
              {selectedApReconciliation && (
                <div className="space-y-3 border-t border-gray-200 pt-4">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div><h3 className="font-medium">Reconciliation {selectedApReconciliation.asOfDate}</h3>
                      <p className="text-sm text-gray-500">{selectedApReconciliation.status} · prepared by {selectedApReconciliation.createdByUserId}</p></div>
                    {selectedApReconciliation.status === 'Open' && <button className="btn-secondary" disabled={saving}
                      onClick={() => void runAction(() => financeApi.signOffApReconciliation(selectedApReconciliation.id, null), 'AP reconciliation signed off.')}>Sign off</button>}
                  </div>
                  {selectedApReconciliation.lines.map(line => (
                    <p key={line.accountId} className="text-sm">{line.accountCode} · {line.accountName}: subledger {line.subledgerBalance.toFixed(2)}, GL {line.generalLedgerBalance.toFixed(2)}, variance {line.variance.toFixed(2)}</p>
                  ))}
                </div>
              )}
            </div>

            <div className="card space-y-4 p-5">
              <div className="flex flex-wrap items-end justify-between gap-3">
                <div>
                  <h2 className="font-semibold">Native subledger reconciliations</h2>
                  <p className="text-sm text-gray-500">AR, inventory, payroll liabilities, deposits, and tenant provider settlements are calculated from source records.</p>
                </div>
                <div className="flex flex-wrap gap-2">
                  <select className="input-field" aria-label="Subledger type" value={controlReconciliationType}
                    onChange={event => setControlReconciliationType(event.target.value)}>
                    {['AR', 'Inventory', 'PayrollLiability', 'Deposits', 'ProviderSettlement'].map(type =>
                      <option key={type} value={type}>{type === 'PayrollLiability' ? 'Payroll liabilities' : type === 'ProviderSettlement' ? 'Provider settlement' : type}</option>)}
                  </select>
                  <input className="input-field" type="date" aria-label="Subledger reconciliation date" value={controlReconciliationDate}
                    onChange={event => setControlReconciliationDate(event.target.value)} />
                  <button className="btn-secondary" disabled={saving} onClick={previewControlReconciliation}>Preview</button>
                  <button className="btn-primary" disabled={saving || !controlReconciliationPreview?.isComplete}
                    onClick={createControlReconciliation}>Prepare reconciliation</button>
                </div>
              </div>

              {controlReconciliationPreview && (
                <div className="space-y-3 border-t border-gray-100 pt-4">
                  {controlReconciliationPreview.issues.length > 0 ? (
                    <div role="alert" className="rounded-lg border border-amber-200 bg-amber-50 p-3 text-sm text-amber-800">
                      <p className="font-medium">This reconciliation is incomplete.</p>
                      <ul className="mt-2 list-disc pl-5">
                        {controlReconciliationPreview.issues.map(issue => <li key={issue}>{issue}</li>)}
                      </ul>
                    </div>
                  ) : <p className="text-sm text-green-700">Source subledger data is complete for this scope.</p>}
                  {controlReconciliationPreview.lines.length > 0 && (
                    <div className="overflow-x-auto">
                      <table className="w-full text-left text-sm">
                        <thead className="text-xs uppercase text-gray-500"><tr><th className="py-2">Account</th><th className="py-2">Subledger balance</th><th className="py-2">Source</th></tr></thead>
                        <tbody className="divide-y divide-gray-100">{controlReconciliationPreview.lines.map(line =>
                          <tr key={line.accountId}>
                            <td className="py-2 font-mono text-xs">{line.accountId.slice(0, 8)}</td>
                            <td className="py-2 tabular-nums">{line.balance.toFixed(2)}</td>
                            <td className="py-2 text-gray-500">{line.sourceReference}</td>
                          </tr>)}</tbody>
                      </table>
                    </div>
                  )}
                </div>
              )}

              {selectedControlReconciliation && (
                <div className="space-y-3 border-t border-gray-200 pt-4">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div>
                      <h3 className="font-medium">{selectedControlReconciliation.reconciliationType} · {selectedControlReconciliation.asOfDate}</h3>
                      <p className="text-sm text-gray-500">{selectedControlReconciliation.status} · prepared by {selectedControlReconciliation.createdByUserId}</p>
                    </div>
                    {selectedControlReconciliation.status !== 'SignedOff' && (
                      <div className="flex flex-wrap gap-2">
                        {selectedControlReconciliation.status === 'Variance' && (
                          <input className="input-field" aria-label="Variance sign-off note" placeholder="Variance review note"
                            value={controlSignoffNote} onChange={event => setControlSignoffNote(event.target.value)} />
                        )}
                        <button className="btn-secondary"
                          disabled={saving || (selectedControlReconciliation.status === 'Variance' && !controlSignoffNote.trim())}
                          onClick={() => void runAction(
                            () => financeApi.signOffControlReconciliation(
                              selectedControlReconciliation.id,
                              controlSignoffNote.trim() || null,
                            ),
                            'Subledger reconciliation signed off.',
                          )}>Sign off</button>
                      </div>
                    )}
                  </div>
                  {selectedControlReconciliation.lines.map(line => (
                    <p key={line.accountId} className="text-sm">
                      {line.accountCode} · {line.accountName}: subledger {line.subledgerBalance.toFixed(2)}, GL {line.generalLedgerBalance.toFixed(2)}, variance {line.variance.toFixed(2)}
                    </p>
                  ))}
                </div>
              )}
            </div>
          </div>}

          {apPanel === 'exceptions' && (
            <div className="space-y-3">
              <div><h2 className="font-semibold">Three-way match exceptions</h2><p className="text-sm text-gray-500">Review mismatches before approving the linked AP invoice.</p></div>
              {apMatchExceptions.length === 0 ? <EmptyState title="No open match exceptions" description="Invoice quantity or price variances will appear here for review." /> :
                apMatchExceptions.map(exception => (
                  <div key={exception.id} className="card space-y-3 p-4">
                    <div className="flex flex-wrap justify-between gap-3">
                      <div><h3 className="font-medium">{exception.supplierName} · {exception.invoiceNumber ?? exception.invoiceId.slice(0, 8)}</h3>
                        <p className="text-sm text-gray-600">{exception.exceptionType}: {exception.details}</p></div>
                      <span className="text-xs text-amber-800">{exception.status}</span>
                    </div>
                    <div className="flex gap-2">
                      <input className="input-field flex-1" aria-label={`Resolution reason for ${exception.invoiceNumber ?? exception.id}`}
                        placeholder="Approval reason" value={matchExceptionReasons[exception.id] ?? ''}
                        onChange={event => setMatchExceptionReasons(current => ({ ...current, [exception.id]: event.target.value }))} />
                      <button className="btn-secondary" disabled={saving} onClick={() => void resolveMatchException(exception.id)}>Resolve</button>
                    </div>
                  </div>
                ))}
            </div>
          )}
        </div>
      )}

      {section === 'bank' && (
        <div className="space-y-5">
          <div className="card space-y-3 p-5">
            <h2 className="font-semibold">Configure bank account</h2>
            <div className="grid gap-3 md:grid-cols-6">
              <input className="input-field" placeholder="Account name" value={bankAccountForm.name} onChange={event => setBankAccountForm(form => ({ ...form, name: event.target.value }))}  aria-label="Account name"/>
              <select className="input-field" value={bankAccountForm.glAccountId} onChange={event => setBankAccountForm(form => ({ ...form, glAccountId: event.target.value }))} aria-label="General ledger account">
                <option value="">GL cash account</option>{accountsOfType('Asset').filter(account => account.normalBalance === 'Debit').map(account => <option key={account.id} value={account.id}>{account.code} — {account.name}</option>)}
              </select>
              <input className="input-field" placeholder="Account mask (optional)" value={bankAccountForm.accountNumberMask} onChange={event => setBankAccountForm(form => ({ ...form, accountNumberMask: event.target.value }))}  aria-label="Account mask (optional)"/>
              <select required className="input-field" value={bankAccountForm.currencyCode} onChange={event => setBankAccountForm(form => ({ ...form, currencyCode: event.target.value }))} aria-label="Bank account currency">
                <option value="">Select currency...</option>{currencies.map(currency => <option key={currency.code} value={currency.code}>{currency.code}</option>)}
              </select>
              <input className="input-field" type="number" step="0.0001" placeholder="Opening balance" value={bankAccountForm.openingBalance} onChange={event => setBankAccountForm(form => ({ ...form, openingBalance: event.target.value }))}  aria-label="Opening balance"/>
              <button className="btn-primary" disabled={saving || !bankAccountForm.name.trim() || !bankAccountForm.glAccountId || !bankAccountForm.currencyCode} onClick={createBankAccount}><Plus size={15} className="mr-1 inline" />Add bank</button>
            </div>
          </div>
          <div className="card overflow-x-auto">
            <div className="border-b border-gray-100 p-5"><h2 className="font-semibold">Bank accounts</h2></div>
            <table className="w-full text-left text-sm">
              <thead className="bg-gray-50 text-xs uppercase text-gray-500"><tr><th className="px-5 py-3">Account</th><th className="px-5 py-3">Currency</th><th className="px-5 py-3">Opening balance</th><th className="px-5 py-3">GL account</th><th className="px-5 py-3">Status</th></tr></thead>
              <tbody className="divide-y divide-gray-100">{bankAccounts.map(account => <tr key={account.id}>
                <td className="px-5 py-3">{account.name}{account.accountNumberMask ? ` · ${account.accountNumberMask}` : ''}</td>
                <td className="px-5 py-3">{account.currencyCode}</td><td className="px-5 py-3">{account.openingBalance.toFixed(4)}</td>
                <td className="px-5 py-3">{accounts.find(item => item.id === account.glAccountId)?.code ?? 'Unmapped'}</td>
                <td className="px-5 py-3">{account.isActive ? 'Active' : 'Inactive'}</td>
              </tr>)}</tbody>
            </table>
            {bankAccounts.length === 0 && <EmptyState title="No bank accounts" description="Map a tenant chart-of-accounts asset to enable settlement and reconciliation." />}
          </div>

          <div className="card space-y-3 p-5">
            <h2 className="font-semibold">Start statement reconciliation</h2>
            <div className="grid gap-3 md:grid-cols-6">
              <select className="input-field" value={reconciliationForm.bankAccountId} onChange={event => setReconciliationForm(form => ({ ...form, bankAccountId: event.target.value }))} aria-label="Bank account to reconcile">
                <option value="">Bank account</option>{activeBankAccounts.map(account => <option key={account.id} value={account.id}>{account.name} ({account.currencyCode})</option>)}
              </select>
              <input className="input-field" type="date" value={reconciliationForm.statementFrom} onChange={event => setReconciliationForm(form => ({ ...form, statementFrom: event.target.value }))} aria-label="Statement period start date" />
              <input className="input-field" type="date" value={reconciliationForm.statementTo} onChange={event => setReconciliationForm(form => ({ ...form, statementTo: event.target.value }))} aria-label="Statement period end date" />
              <input className="input-field" type="number" step="0.0001" placeholder="Opening balance" value={reconciliationForm.openingBalance} onChange={event => setReconciliationForm(form => ({ ...form, openingBalance: event.target.value }))}  aria-label="Opening balance"/>
              <input className="input-field" type="number" step="0.0001" placeholder="Closing balance" value={reconciliationForm.closingBalance} onChange={event => setReconciliationForm(form => ({ ...form, closingBalance: event.target.value }))}  aria-label="Closing balance"/>
              <button className="btn-primary" disabled={saving || !reconciliationForm.bankAccountId || !reconciliationForm.statementFrom || !reconciliationForm.statementTo} onClick={createReconciliation}>Start reconciliation</button>
            </div>
          </div>

          <div className="grid gap-5 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.3fr)]">
            <div className="card overflow-x-auto">
              <div className="border-b border-gray-100 p-5"><h2 className="font-semibold">Statements</h2></div>
              <table className="w-full text-left text-sm">
                <thead className="bg-gray-50 text-xs uppercase text-gray-500"><tr><th className="px-4 py-3">Period</th><th className="px-4 py-3">Account</th><th className="px-4 py-3">Status</th><th className="px-4 py-3">Open</th></tr></thead>
                <tbody className="divide-y divide-gray-100">{reconciliations.map(item => <tr key={item.id}>
                  <td className="px-4 py-3">{item.statementFrom} – {item.statementTo}</td>
                  <td className="px-4 py-3">{bankAccounts.find(account => account.id === item.bankAccountId)?.name ?? 'Bank'}</td>
                  <td className="px-4 py-3">{item.status}</td>
                  <td className="px-4 py-3"><button className="text-brand-700" onClick={() => void selectReconciliation(item.id)}>Review</button></td>
                </tr>)}</tbody>
              </table>
              {reconciliations.length === 0 && <EmptyState title="No statements" description="Start a statement reconciliation to import bank activity." />}
            </div>
            {selectedReconciliation && (
              <div className="card space-y-4 p-5">
                <div className="flex flex-wrap items-start justify-between gap-2">
                  <div><h2 className="font-semibold">Statement {selectedReconciliation.statementFrom} – {selectedReconciliation.statementTo}</h2>
                    <p className="text-sm text-gray-500">Opening {selectedReconciliation.openingBalance.toFixed(4)} · Closing {selectedReconciliation.closingBalance.toFixed(4)} · {selectedReconciliation.status}</p>
                  </div>
                  {selectedReconciliation.status === 'Draft' && <button className="btn-primary" disabled={saving} onClick={() => void runAction(() => financeApi.completeBankReconciliation(selectedReconciliation.id), 'Bank reconciliation completed.')}>Complete</button>}
                </div>
                {selectedReconciliation.status === 'Draft' && (
                  <div className="grid gap-2 sm:grid-cols-2">
                    <input className="input-field" type="date" value={statementForm.transactionDate} min={selectedReconciliation.statementFrom} max={selectedReconciliation.statementTo} onChange={event => setStatementForm(form => ({ ...form, transactionDate: event.target.value }))} aria-label="Statement transaction date" />
                    <input className="input-field" type="number" step="0.0001" placeholder="Signed amount (+ deposit, - withdrawal)" value={statementForm.amount} onChange={event => setStatementForm(form => ({ ...form, amount: event.target.value }))}  aria-label="Signed amount (+ deposit, - withdrawal)"/>
                    <input className="input-field" placeholder="Description" value={statementForm.description} onChange={event => setStatementForm(form => ({ ...form, description: event.target.value }))}  aria-label="Description"/>
                    <input className="input-field" placeholder="External reference" value={statementForm.externalReference} onChange={event => setStatementForm(form => ({ ...form, externalReference: event.target.value }))}  aria-label="External reference"/>
                    <button className="btn-secondary sm:col-span-2" disabled={saving || !statementForm.transactionDate || !statementForm.amount || Number(statementForm.amount) === 0} onClick={importTransaction}>Import statement transaction</button>
                  </div>
                )}
                <div className="space-y-3">
                  {(selectedReconciliation.transactions ?? []).map(item => (
                    <div key={item.id} className="rounded-lg border border-gray-200 p-3">
                      <div className="flex flex-wrap justify-between gap-2 text-sm">
                        <span>{item.transactionDate} · {item.description || item.externalReference || 'Statement entry'}</span>
                        <strong>{item.amount.toFixed(4)}</strong>
                      </div>
                      {item.matchedJournalLineId ? <p className="mt-1 text-xs text-green-700">Matched journal line {item.matchedJournalLineId}</p> : selectedReconciliation.status === 'Draft' && (
                        <div className="mt-2 flex flex-wrap gap-2">
                          <button className="btn-ghost text-sm" disabled={saving} onClick={() => void loadMatchOptions(item.id)}>Find posted journal lines</button>
                          {(matchOptions[item.id]?.length ?? 0) > 0 ? (
                            <>
                              <select className="input-field min-w-64 flex-1" value={selectedMatches[item.id] ?? ''} onChange={event => setSelectedMatches(current => ({ ...current, [item.id]: event.target.value }))} aria-label="Item ID">
                                <option value="">Select exact match</option>{(matchOptions[item.id] ?? []).map(option => <option key={option.id} value={option.id}>{option.journalDate} · {option.code} {option.name} · {option.transactionCurrencyCode ?? 'base'} {option.transactionAmount ?? (option.debit - option.credit)}</option>)}
                              </select>
                              <button className="btn-secondary" disabled={saving || !selectedMatches[item.id]} onClick={() => matchTransaction(item.id)}><Check size={14} className="mr-1 inline" />Match</button>
                            </>
                          ) : null}
                        </div>
                      )}
                    </div>
                  ))}
                </div>
              </div>
            )}
          </div>
        </div>
      )}
    </section>
  );
}

function InvoiceEditor({
  type, form, onChange, onSubmit, parties, accounts, currencies, venues, selectedVenueId, basis, saving,
  purchaseOrders = [], purchaseOrderId = '', onPurchaseOrderChange, submitLabel, title,
}: {
  type: 'ar' | 'ap';
  form: InvoiceForm;
  onChange: (form: InvoiceForm) => void;
  onSubmit: () => void;
  parties: { id: string; name: string }[];
  accounts: FinanceAccountDto[];
  currencies: Props['currencies'];
  venues: VenueDto[];
  selectedVenueId: string;
  basis: string;
  saving: boolean;
  purchaseOrders?: PurchaseOrderDto[];
  purchaseOrderId?: string;
  onPurchaseOrderChange?: (id: string) => void;
  submitLabel?: string;
  title?: string;
}) {
  const operationType = type === 'ar' ? 'Revenue' : purchaseOrderId ? 'Asset' : 'Expense';
  const subledgerType = type === 'ar' ? 'Asset' : 'Liability';
  const taxType = type === 'ar' ? 'Liability' : 'Asset';
  const accountOptions = (accountType: string) =>
    accounts.filter(account => account.accountType === accountType && account.isActive);
  const update = (key: keyof InvoiceForm, value: string) => onChange({ ...form, [key]: value });
  return (
    <div className="card space-y-4 p-5">
      <div>
        <h2 className="font-semibold">{title ?? `Create ${type.toUpperCase()} invoice`}</h2>
        <p className="text-xs text-gray-500">{basis} basis · FX uses the approved rate effective on the invoice date.</p>
      </div>
      <div className="grid gap-3 md:grid-cols-4">
        <select className="input-field" value={form.partyId} onChange={event => update('partyId', event.target.value)} aria-label="Party ID">
          <option value="">{type === 'ar' ? 'Customer' : 'Supplier'}</option>
          {parties.map(party => <option key={party.id} value={party.id}>{party.name}</option>)}
        </select>
        <input className="input-field" placeholder="Invoice number" value={form.invoiceNumber} onChange={event => update('invoiceNumber', event.target.value)}  aria-label="Invoice number"/>
        <input className="input-field" type="date" value={form.invoiceDate} onChange={event => update('invoiceDate', event.target.value)}  aria-label="Invoice Date"/>
        {type === 'ap' && (
          <select className="input-field" aria-label="Received purchase order" value={purchaseOrderId}
            onChange={event => onPurchaseOrderChange?.(event.target.value)}>
            <option value="">No purchase order link</option>
            {purchaseOrders.map(order => (
              <option key={order.id} value={order.id}>
                {order.supplierName} · {order.totalCost.toFixed(2)} · {order.id.slice(0, 8)}
              </option>
            ))}
          </select>
        )}
        <select required className="input-field" value={form.currencyCode} disabled={Boolean(purchaseOrderId)} onChange={event => update('currencyCode', event.target.value)} aria-label="Currency Code">
          <option value="">Select currency...</option>
          {currencies.map(currency => <option key={currency.code} value={currency.code}>{currency.code} — {currency.name}</option>)}
        </select>
        <input className="input-field" type="number" min="0.0001" step="0.0001" placeholder="Subtotal" value={form.subtotal} disabled={Boolean(purchaseOrderId)} onChange={event => update('subtotal', event.target.value)}  aria-label="Subtotal"/>
        <input className="input-field" type="number" min="0" step="0.0001" placeholder="Tax" value={form.tax} onChange={event => update('tax', event.target.value)}  aria-label="Tax"/>
        <input className="input-field" type="date" aria-label="Due date" value={form.dueDate} onChange={event => update('dueDate', event.target.value)} />
        <input className="input-field" placeholder="Memo (optional)" value={form.memo} onChange={event => update('memo', event.target.value)}  aria-label="Memo (optional)"/>
        <select className="input-field" value={form.operationAccountId} onChange={event => update('operationAccountId', event.target.value)} aria-label="Operation Account ID">
          <option value="">{type === 'ap' && purchaseOrderId ? 'Inventory asset account' : `${operationType} account`}</option>{accountOptions(operationType).map(account => <option key={account.id} value={account.id}>{account.code} — {account.name}</option>)}
        </select>
        {basis === 'Accrual' && (
          <select className="input-field" value={form.subledgerAccountId} onChange={event => update('subledgerAccountId', event.target.value)} aria-label="Subledger Account ID">
            <option value="">{type === 'ar' ? 'Receivable account' : 'Payable account'}</option>{accountOptions(subledgerType).map(account => <option key={account.id} value={account.id}>{account.code} — {account.name}</option>)}
          </select>
        )}
        {Number(form.tax) > 0 && (
          <select className="input-field" value={form.taxAccountId} onChange={event => update('taxAccountId', event.target.value)} aria-label="Tax Account ID">
            <option value="">{type === 'ar' ? 'Tax payable account' : 'Recoverable tax account'}</option>{accountOptions(taxType).map(account => <option key={account.id} value={account.id}>{account.code} — {account.name}</option>)}
          </select>
        )}
        <button className="btn-primary" disabled={saving || !form.partyId || !form.invoiceNumber.trim() || !form.currencyCode || !form.subtotal || !form.operationAccountId || (basis === 'Accrual' && !form.subledgerAccountId) || (Number(form.tax) > 0 && !form.taxAccountId)} onClick={onSubmit}>
          <Plus size={15} className="mr-1 inline" />{submitLabel ?? 'Create invoice'}
        </button>
      </div>
      {selectedVenueId && <p className="text-xs text-gray-500">Posting venue: {venues.find(venue => venue.id === selectedVenueId)?.name ?? selectedVenueId}</p>}
    </div>
  );
}

function InvoiceTable({
  type, invoices, parties, saving, onSettle, onEditDraft, onPostDraft,
}: {
  type: 'ar' | 'ap';
  invoices: FinanceInvoiceDto[];
  parties: { id: string; name: string }[];
  saving: boolean;
  onSettle?: (invoice: FinanceInvoiceDto) => void;
  onEditDraft?: (invoice: FinanceInvoiceDto) => void;
  onPostDraft?: (invoice: FinanceInvoiceDto) => void;
}) {
  const open = invoices.filter(invoice => invoice.balance > 0 && invoice.status !== 'Voided');
  return (
    <div className="card overflow-x-auto">
      <div className="border-b border-gray-100 p-5"><h2 className="font-semibold">{type === 'ar' ? 'Customer invoices' : 'Supplier invoices'}</h2></div>
      <table className="w-full text-left text-sm">
        <thead className="bg-gray-50 text-xs uppercase text-gray-500"><tr><th className="px-4 py-3">Number</th>{type === 'ap' && <th className="px-4 py-3">Purchase order</th>}<th className="px-4 py-3">Party</th><th className="px-4 py-3">Date / due</th><th className="px-4 py-3">Total</th><th className="px-4 py-3">Balance</th><th className="px-4 py-3">Status</th><th className="px-4 py-3">Action</th></tr></thead>
        <tbody className="divide-y divide-gray-100">{invoices.map(invoice => <tr key={invoice.id}>
          <td className="px-4 py-3 font-medium">{invoice.invoiceNumber}</td>
          {type === 'ap' && <td className="px-4 py-3">{invoice.purchaseOrderId?.slice(0, 8) ?? '—'}</td>}
          <td className="px-4 py-3">{parties.find(party => party.id === (type === 'ar' ? invoice.customerId : invoice.supplierId))?.name ?? '—'}</td>
          <td className="px-4 py-3">{invoice.invoiceDate}{invoice.dueDate ? ` / ${invoice.dueDate}` : ''}</td>
          <td className="px-4 py-3">{invoice.total.toFixed(4)} {invoice.currencyCode}</td>
          <td className="px-4 py-3">{invoice.balance.toFixed(4)} {invoice.currencyCode}</td>
          <td className="px-4 py-3">{invoice.status}</td>
          <td className="px-4 py-3">
            <div className="flex gap-3">
              {invoice.balance > 0 && invoice.status !== 'Draft' && onSettle && <button className="text-xs font-medium text-brand-700" disabled={saving} onClick={() => onSettle(invoice)}>{type === 'ar' ? 'Receive' : 'Pay'}</button>}
              {type === 'ap' && invoice.status === 'Draft' && onEditDraft && <button className="text-xs font-medium text-brand-700" disabled={saving} onClick={() => onEditDraft(invoice)}>Edit</button>}
              {type === 'ap' && invoice.status === 'Draft' && onPostDraft && <button className="text-xs font-medium text-green-700" disabled={saving} onClick={() => onPostDraft(invoice)}>Post</button>}
            </div>
          </td>
        </tr>)}</tbody>
      </table>
      {open.length === 0 && <EmptyState title={type === 'ar' ? 'No open customer invoices' : 'No open supplier invoices'} description="Create an invoice to record a receivable or payable." />}
    </div>
  );
}

function SettlementEditor({
  invoice, bankAccounts, form, onChange, onSubmit, saving,
}: {
  invoice: FinanceInvoiceDto;
  bankAccounts: FinanceBankAccountDto[];
  form: SettlementForm;
  onChange: (form: SettlementForm) => void;
  onSubmit: () => void;
  saving: boolean;
}) {
  const bank = bankAccounts.find(account => account.id === form.bankAccountId);
  return (
    <div className="card space-y-3 p-5">
      <h2 className="font-semibold">Settle invoice {invoice.invoiceNumber}</h2>
      <p className="text-sm text-gray-500">Outstanding {invoice.balance.toFixed(4)} {invoice.currencyCode}. Enter the amount received/paid in the selected bank account currency.</p>
      <div className="grid gap-3 md:grid-cols-5">
        <input className="input-field" type="number" min="0.0001" step="0.0001" placeholder={`Applied (${invoice.currencyCode})`} value={form.invoiceAmount} onChange={event => onChange({ ...form, invoiceAmount: event.target.value })}  aria-label={`Applied (${invoice.currencyCode})`}/>
        <select className="input-field" value={form.bankAccountId} onChange={event => onChange({ ...form, bankAccountId: event.target.value })} aria-label="Bank Account ID">
          <option value="">Bank account</option>{bankAccounts.map(account => <option key={account.id} value={account.id}>{account.name} ({account.currencyCode})</option>)}
        </select>
        <input className="input-field" type="number" min="0.0001" step="0.0001" placeholder={bank ? `Amount (${bank.currencyCode})` : 'Amount'} value={form.amount} onChange={event => onChange({ ...form, amount: event.target.value })}  aria-label={bank ? `Amount (${bank.currencyCode})` : 'Amount'}/>
        <input className="input-field" type="date" value={form.transactionDate} onChange={event => onChange({ ...form, transactionDate: event.target.value })}  aria-label="Transaction Date"/>
        <input className="input-field" placeholder="Method (optional)" value={form.paymentMethod} onChange={event => onChange({ ...form, paymentMethod: event.target.value })}  aria-label="Method (optional)"/>
        <input className="input-field" placeholder="Reference (optional)" value={form.reference} onChange={event => onChange({ ...form, reference: event.target.value })}  aria-label="Reference (optional)"/>
      </div>
      <button className="btn-primary" disabled={saving || !form.bankAccountId || !form.invoiceAmount || Number(form.invoiceAmount) <= 0 || !form.amount || Number(form.amount) <= 0} onClick={onSubmit}>Post settlement</button>
    </div>
  );
}
