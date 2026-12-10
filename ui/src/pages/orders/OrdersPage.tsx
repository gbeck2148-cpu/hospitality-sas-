import { confirmAction, promptAction } from '../../components/shared';
import { useEffect, useMemo, useState } from 'react';
import { Plus, Search, X, Minus } from 'lucide-react';
import { ordersApi, menuItemsApi, promotionsApi, staffApi, diningTablesApi, paymentsApi, giftCardsApi, loyaltyApi } from '../../lib/services';
import { useApi } from '../../hooks/useApi';
import { LoadingSpinner, ErrorBanner, EmptyState, VenueSelector } from '../../components/shared';
import { Modal } from '../venues/VenuesPage';
import { useEntitlements } from '../../hooks/useEntitlements';
import {
  isDraftItemizedSplitPlanValid,
  OrderSplitPlanBuilder,
  OrderSplitsPanel,
  type DraftOrderLine,
  type DraftOrderSplitPlan,
} from './OrderSplitsPanel';

type CollectionOrder = {
  id: string; orderNumber: number; total: number; paymentStatus: string; latestPaymentStatus: string | null;
};
type OrderLineDraft = { id: string; menuItemId: string; quantity: number; notes: string };
type CollectionForm = {
  partnerCode: string; accountNumber: string; accountName: string; email: string;
  expiryMonth: string; expiryYear: string; cvv: string;
};

function createOrderLineDraft(): OrderLineDraft {
  return { id: crypto.randomUUID(), menuItemId: '', quantity: 1, notes: '' };
}

function OrderRouteStrip({ status, fulfillmentType }: { status: string; fulfillmentType: string }) {
  const stops = [
    'Placed',
    'Confirmed',
    'Preparing',
    'Ready',
    ...(fulfillmentType === 'Delivery' ? ['OutForDelivery'] : []),
    'Completed',
  ];
  const currentStop = stops.indexOf(status);

  if (status === 'Cancelled') {
    return <span className="whitespace-nowrap text-xs font-semibold text-[#9b3b2b]">Route stopped</span>;
  }

  return (
    <div className="flex items-center gap-1" role="img" aria-label={`${status} on ${fulfillmentType.toLowerCase()} route`}>
      {stops.map((stop, index) => (
        <span key={stop} aria-hidden="true" className="flex items-center">
          <span className={`h-2 w-2 rounded-full ${index === currentStop ? 'bg-[#f3c84b] ring-2 ring-[#f3c84b]/30' : index < currentStop ? 'bg-[#17483a]' : 'bg-[#c6cec3]'}`} />
          {index < stops.length - 1 && (
            <span className={`h-px w-3 ${index < currentStop ? 'bg-[#17483a]' : 'bg-[#c6cec3]'}`} />
          )}
        </span>
      ))}
    </div>
  );
}

function PaymentDetailsStep({
  total,
  ready,
  paymentMethod,
  customerPhone,
  locked,
  formatMoney,
  onPaymentMethodChange,
  onCustomerPhoneChange,
}: {
  total: number;
  ready: boolean;
  paymentMethod: string;
  customerPhone: string;
  locked: boolean;
  formatMoney: (amount: number) => string;
  onPaymentMethodChange: (value: string) => void;
  onCustomerPhoneChange: (value: string) => void;
}) {
  return (
    <section className="space-y-4 rounded-lg border border-[#d8ded5] bg-[#f7f5eb] p-4">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h3 className="text-base font-semibold text-[#173c32]">Payment handoff</h3>
          <p className="mt-1 text-sm text-[#52645c]">Choose how to collect and add contact details now.</p>
        </div>
        <div className="text-right">
          <p className="text-xs font-medium uppercase tracking-wide text-[#52645c]">{ready ? 'Confirmed total' : 'Final total pending'}</p>
          <p className="text-xl font-semibold tabular-nums text-[#173c32]">{ready ? formatMoney(total) : 'Checking…'}</p>
        </div>
      </div>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className="block text-sm font-medium text-[#354b40]">
          Payment method
          <select
            required
            value={paymentMethod}
            onChange={event => onPaymentMethodChange(event.target.value)}
            disabled={locked}
            className="input-field mt-1"
          >
            <option value="">Choose method…</option>
            <option value="cash">Cash</option>
            <option value="mobile_money">Mobile Money</option>
            <option value="card">Card</option>
            <option value="bank_transfer">Bank transfer</option>
          </select>
        </label>
        <label className="block text-sm font-medium text-[#354b40]">
          Customer phone <span className="font-normal text-[#52645c]">(optional)</span>
          <input
            type="tel"
            autoComplete="tel"
            maxLength={40}
            value={customerPhone}
            onChange={event => onCustomerPhoneChange(event.target.value)}
            disabled={locked}
            className="input-field mt-1"
            placeholder="Contact number"
          />
        </label>
      </div>
    </section>
  );
}

function CollectionSetupNotices({
  failures,
  error,
  ready,
  busy,
  onRetry,
}: {
  failures: string[];
  error: string | null;
  ready: boolean;
  busy: boolean;
  onRetry: () => void;
}) {
  return (
    <>
      {failures.length > 0 && (
        <div role="alert" className="rounded-md border border-[#ead18b] bg-[#fff7d9] p-3 text-sm text-[#574613]">
          <p className="font-semibold">Some optional order setup did not apply.</p>
          <ul className="mt-1 list-disc pl-5">
            {failures.map((failure, index) => <li key={`${failure}-${index}`}>{failure}</li>)}
          </ul>
          <p className="mt-2">{ready ? 'Collection is available at the confirmed saved total below.' : 'Once the saved total is confirmed, collection can continue with any successful adjustments.'}</p>
        </div>
      )}
      {!ready && !error && (
        <p role="status" className="text-sm text-[#52645c]">Confirming the saved total after order adjustments…</p>
      )}
      {error && (
        <div role="alert" className="flex flex-wrap items-center justify-between gap-3 rounded-md border border-[#efc5bb] bg-[#fff1ec] p-3 text-sm text-[#8b3022]">
          <p>{error} Payment stays disabled until the total can be verified.</p>
          <button type="button" className="btn-secondary text-sm" disabled={busy} onClick={onRetry}>
            {busy ? 'Checking…' : 'Retry total check'}
          </button>
        </div>
      )}
    </>
  );
}

const statusBadge: Record<string, string> = {
  Placed: 'bg-[#f8eab3] text-[#533f0c]', Confirmed: 'bg-[#dce9df] text-[#17483a]', Preparing: 'bg-[#f3c84b] text-[#33270b]',
  Ready: 'bg-[#cbded0] text-[#173c32]', OutForDelivery: 'bg-[#dbe7e2] text-[#194e51]', Completed: 'bg-[#e6e9e1] text-[#35463a]', Cancelled: 'bg-[#f8e0d9] text-[#8b3022]',
};
const typeBadge: Record<string, string> = { DineIn: 'bg-[#e8eee5] text-[#17483a]', Pickup: 'bg-[#f7edc6] text-[#533f0c]', Delivery: 'bg-[#e3e8e2] text-[#37493e]' };

export function OrdersPage() {
  const { hasModule } = useEntitlements();
  const [venueId, setVenueId] = useState('');
  const [statusFilter, setStatusFilter] = useState('');
  const { data: workflowOptions, loading: workflowOptionsLoading, error: workflowOptionsError, refresh: refreshWorkflowOptions } = useApi(
    () => ordersApi.workflowOptions(venueId || undefined),
    [venueId]
  );
  const { data: orders, loading, error, refresh } = useApi(
    () => venueId ? ordersApi.list(venueId, statusFilter || undefined) : Promise.resolve([]),
    [venueId, statusFilter]
  );
  const { data: menuItems } = useApi(
    () => venueId ? menuItemsApi.list({ venueId }) : Promise.resolve([]),
    [venueId]
  );
  const { data: diningTables, loading: tablesLoading, error: tablesError } = useApi(
    () => venueId ? diningTablesApi.list(venueId) : Promise.resolve([]),
    [venueId],
    !!venueId
  );

  const [search, setSearch] = useState('');
  const [showCreate, setShowCreate] = useState(false);
  const [collectionOrder, setCollectionOrder] = useState<CollectionOrder | null>(null);
  const [collectionResult, setCollectionResult] = useState<{
    paymentId: string; status: string; clientSecret: string | null; redirectHtml: string | null;
  } | null>(null);
  const [collectionStatusError, setCollectionStatusError] = useState<string | null>(null);
  const [collectionReady, setCollectionReady] = useState(false);
  const [collectionSetupError, setCollectionSetupError] = useState<string | null>(null);
  const [setupFailures, setSetupFailures] = useState<string[]>([]);
  const [manualPaymentReference, setManualPaymentReference] = useState('');
  const [manualPaymentMessage, setManualPaymentMessage] = useState<string | null>(null);
  const [collectionForm, setCollectionForm] = useState<CollectionForm>({
    partnerCode: '', accountNumber: '', accountName: '', email: '',
    expiryMonth: '', expiryYear: '', cvv: '',
  });
  const [selectedOrder, setSelectedOrder] = useState<string | null>(null);
  const [orderDetail, setOrderDetail] = useState<Awaited<ReturnType<typeof ordersApi.get>> | null>(null);
  const [detailLoading, setDetailLoading] = useState(false);
  const [actionLoading, setActionLoading] = useState(false);
  const [formError, setFormError] = useState<string | null>(null);
  const [successMsg, setSuccessMsg] = useState<string | null>(null);
  const [promotionCode, setPromotionCode] = useState('');
  const [giftCardCode, setGiftCardCode] = useState('');
  const [loyaltyAccountId, setLoyaltyAccountId] = useState('');
  const [adjustmentType, setAdjustmentType] = useState<'promotion' | 'discount' | 'comp' | null>(null);
  const [tipAmount, setTipAmount] = useState('');
  const [discountAmount, setDiscountAmount] = useState('');
  const [discountReason, setDiscountReason] = useState('');
  const [compStaffId, setCompStaffId] = useState('');
  const [compReason, setCompReason] = useState('');
  const [voidReason, setVoidReason] = useState('');
  const [voidLineId, setVoidLineId] = useState<string | null>(null);
  const [addMenuItemId, setAddMenuItemId] = useState('');
  const [addQty, setAddQty] = useState('1');
  const [receipt, setReceipt] = useState<Awaited<ReturnType<typeof ordersApi.getReceipt>> | null>(null);

  // Order form state
  const [orderForm, setOrderForm] = useState({
    fulfillmentType: '', channel: '', customerName: '', customerPhone: '', paymentMethod: '',
    diningTableId: '',
  });
  const { data: staffMembers, loading: staffMembersLoading, error: staffMembersError, refresh: refreshStaffMembers } = useApi(
    () => staffApi.list(),
    [],
    showCreate && adjustmentType === 'comp',
  );
  const {
    data: collectionOptions,
    loading: collectionOptionsLoading,
    error: collectionOptionsError,
    refresh: refreshCollectionOptions,
  } = useApi(
    () => paymentsApi.collectionOptions(),
    [],
    showCreate && !!collectionOrder && orderForm.paymentMethod !== ''
      && !['cash', 'bank_transfer'].includes(orderForm.paymentMethod)
  );
  const fulfillmentType = orderForm.fulfillmentType || workflowOptions?.fulfillmentTypes[0] || '';
  const channel = orderForm.channel || workflowOptions?.channels[0] || '';
  const collectionPartnerType = orderForm.paymentMethod === 'card' ? 'card' : 'momo';
  const collectionPartners = (collectionOptions?.partners ?? [])
    .filter(partner => partner.accountType.toLowerCase() === collectionPartnerType);
  const selectedCollectionPartner = collectionPartners.find(partner => partner.code === collectionForm.partnerCode);
  const collectionAttemptFailed = collectionOrder?.paymentStatus !== 'Paid'
    && (collectionOrder?.latestPaymentStatus === 'Failed'
      || collectionOrder?.latestPaymentStatus === 'Cancelled');
  const usesHostedCardCheckout = orderForm.paymentMethod === 'card'
    && collectionOptions?.supportsHostedCardCheckout === true
    && collectionPartners.length === 0;
  const isManualPaymentMethod = orderForm.paymentMethod === 'cash' || orderForm.paymentMethod === 'bank_transfer';
  const canCollectPaymentMethod = isManualPaymentMethod
    || (orderForm.paymentMethod === 'mobile_money' && collectionPartners.length > 0)
    || (orderForm.paymentMethod === 'card' && (collectionPartners.length > 0 || usesHostedCardCheckout));
  const statusTransitions = workflowOptions?.allowedTransitions ?? {};
  const currencyFormatter = useMemo(
    () => workflowOptions ? new Intl.NumberFormat(undefined, { style: 'currency', currency: workflowOptions.currencyCode }) : null,
    [workflowOptions?.currencyCode]
  );
  const formatMoney = (amount: number) => currencyFormatter?.format(amount) ?? amount.toFixed(2);
  const [deliveryAddress, setDeliveryAddress] = useState({
    street: '', city: '', region: '', postalCode: '', country: '', notes: '',
  });
  const [orderLines, setOrderLines] = useState<OrderLineDraft[]>(() => [createOrderLineDraft()]);
  const [splitPlan, setSplitPlan] = useState<DraftOrderSplitPlan | null>(null);

  useEffect(() => {
    if (!collectionOrder || !collectionResult || collectionOrder.paymentStatus === 'Paid' || collectionAttemptFailed) return;
    let active = true;
    const timer = window.setInterval(async () => {
      try {
        const order = await ordersApi.get(collectionOrder.id);
        if (active) {
          setCollectionOrder({
            id: order.id,
            orderNumber: Number(order.orderNumber),
            total: order.total,
            paymentStatus: order.paymentStatus,
            latestPaymentStatus: order.latestPaymentStatus,
          });
          setCollectionStatusError(null);
          if (order.paymentStatus === 'Paid') refresh();
        }
      } catch (err) {
        if (active) setCollectionStatusError(err instanceof Error ? err.message : 'Could not refresh payment status.');
      }
    }, 5000);
    return () => {
      active = false;
      window.clearInterval(timer);
    };
  }, [collectionOrder?.id, collectionOrder?.paymentStatus, collectionOrder?.latestPaymentStatus, collectionAttemptFailed, collectionResult?.paymentId, refresh]);

  const filtered = (orders ?? []).filter(o =>
    o.orderNumber.toString().toLowerCase().includes(search.toLowerCase())
  );

  const activeCount = filtered.filter(o => !['Completed', 'Cancelled'].includes(o.status)).length;
  const totalRevenue = filtered.filter(o => o.status !== 'Cancelled').reduce((s, o) => s + o.total, 0);

  const confirmCollectionTotal = async (orderId: string) => {
    setCollectionReady(false);
    setCollectionSetupError(null);
    try {
      const savedOrder = await ordersApi.get(orderId);
      setCollectionOrder({
        id: savedOrder.id,
        orderNumber: Number(savedOrder.orderNumber),
        total: savedOrder.total,
        paymentStatus: savedOrder.paymentStatus,
        latestPaymentStatus: savedOrder.latestPaymentStatus,
      });
      setCollectionReady(true);
    } catch (err) {
      setCollectionSetupError(err instanceof Error
        ? `The saved order total could not be confirmed: ${err.message}`
        : 'The saved order total could not be confirmed. Retry before collecting payment.');
    }
  };

  const handlePlaceOrder = async () => {
    if (!venueId) return;
    if (!workflowOptions || !fulfillmentType || !channel) {
      setFormError('Order setup options are not available. Refresh and try again.');
      return;
    }
    const validLines = orderLines.filter(l => l.menuItemId && l.quantity > 0);
    if (validLines.length === 0) { setFormError('Add at least one item.'); return; }
    if (!orderForm.customerName.trim()) {
      setFormError('Enter the customer name.');
      return;
    }
    if (fulfillmentType === 'Delivery' && !deliveryAddress.street.trim()) {
      setFormError('Enter a delivery street address.');
      return;
    }
    const tip = tipAmount.trim() ? Number(tipAmount) : null;
    if (tip !== null && (!Number.isFinite(tip) || tip < 0)) {
      setFormError('Enter a valid tip amount.');
      return;
    }
    if (adjustmentType === 'promotion' && !promotionCode.trim()) {
      setFormError('Enter a promotion code or choose another adjustment.');
      return;
    }
    const discount = discountAmount.trim() ? Number(discountAmount) : null;
    if (adjustmentType === 'discount'
      && (discount === null || !Number.isFinite(discount) || discount <= 0 || !discountReason.trim())) {
      setFormError('Enter a valid discount amount and reason.');
      return;
    }
    if (adjustmentType === 'comp' && (!compStaffId || !compReason.trim())) {
      setFormError('Select the staff member and enter a comp reason.');
      return;
    }
    const draftSplitLines: DraftOrderLine[] = validLines.map(line => ({
      id: line.id,
      itemName: allMenuItems.find(item => item.id === line.menuItemId)?.name ?? 'Menu item',
      quantity: line.quantity,
    }));
    if (splitPlan?.mode === 'itemized' && !isDraftItemizedSplitPlanValid(splitPlan, draftSplitLines)) {
      setFormError('Complete the item assignments for every split check before creating the order.');
      return;
    }
    if (adjustmentType === 'comp'
      && !await confirmAction('Comp this order? This applies a 100% discount and records the comp reason.')) {
      return;
    }

    setActionLoading(true);
    setFormError(null);
    setCollectionSetupError(null);
    setSetupFailures([]);
    let orderCreated = false;
    try {
      const placedOrder = await ordersApi.place({
        venueId,
        fulfillmentType,
        channel,
        diningTableId: fulfillmentType === 'DineIn' && orderForm.diningTableId
          ? orderForm.diningTableId
          : undefined,
        lines: validLines.map(l => ({ menuItemId: l.menuItemId, quantity: l.quantity, notes: l.notes.trim() || undefined })),
        customerName: orderForm.customerName.trim(),
        deliveryAddress: fulfillmentType === 'Delivery'
          ? {
              street: deliveryAddress.street.trim(),
              city: deliveryAddress.city.trim() || undefined,
              region: deliveryAddress.region.trim() || undefined,
              postalCode: deliveryAddress.postalCode.trim() || undefined,
              country: deliveryAddress.country.trim() || undefined,
              notes: deliveryAddress.notes.trim() || undefined,
            }
          : undefined,
      });
      orderCreated = true;
      setCollectionOrder({
        id: placedOrder.id,
        orderNumber: placedOrder.orderNumber,
        total: placedOrder.total,
        paymentStatus: 'Unpaid',
        latestPaymentStatus: null,
      });
      setCollectionReady(false);
      setCollectionForm({
        partnerCode: '', accountNumber: '', accountName: '', email: '',
        expiryMonth: '', expiryYear: '', cvv: '',
      });
      setCollectionResult(null);
      setManualPaymentReference('');
      setManualPaymentMessage(null);
      setOrderForm(current => ({ ...current, customerPhone: '', paymentMethod: '' }));

      const failures: string[] = [];
      const trySetup = async (label: string, operation: () => Promise<unknown>) => {
        try {
          await operation();
        } catch (err) {
          failures.push(`${label}: ${err instanceof Error ? err.message : 'could not be applied.'}`);
        }
      };

      if (tip !== null) {
        await trySetup('Tip', () => ordersApi.setTip(placedOrder.id, tip));
      }
      if (adjustmentType === 'promotion') {
        await trySetup('Promotion', () => promotionsApi.redeem(placedOrder.id, promotionCode.trim().toUpperCase()));
      } else if (adjustmentType === 'discount' && discount !== null) {
        await trySetup('Manual discount', () => ordersApi.applyDiscount(placedOrder.id, discount, discountReason.trim()));
      } else if (adjustmentType === 'comp') {
        await trySetup('Comp', () => ordersApi.comp(placedOrder.id, compStaffId, compReason.trim()));
      }
      if (splitPlan) {
        await trySetup('Bill split', async () => {
          if (splitPlan.mode === 'even') {
            await ordersApi.createEvenSplits(placedOrder.id, splitPlan.count);
            return;
          }
          const savedOrder = await ordersApi.get(placedOrder.id);
          const unmatchedLines = savedOrder.lines.filter(line => !line.isVoided);
          const mappedLines = validLines.map(line => {
            const note = line.notes.trim();
            const matchIndex = unmatchedLines.findIndex(savedLine =>
              savedLine.menuItemId === line.menuItemId
              && savedLine.quantity === line.quantity
              && (savedLine.notes ?? '') === note);
            if (matchIndex < 0) {
              const itemName = allMenuItems.find(item => item.id === line.menuItemId)?.name ?? 'an item';
              throw new Error(`Could not match "${itemName}" to its saved order line.`);
            }
            const savedLine = unmatchedLines[matchIndex];
            if (!savedLine) {
              throw new Error('A saved order line could not be matched for itemized splitting.');
            }
            unmatchedLines.splice(matchIndex, 1);
            return { draftLineId: line.id, orderLineItemId: savedLine.id };
          });
          await ordersApi.createItemizedSplits(placedOrder.id, splitPlan.labels.map((label, index) => ({
            label: label.trim(),
            lineAllocations: mappedLines
              .map(line => ({
                orderLineItemId: line.orderLineItemId,
                quantity: splitPlan.allocations[line.draftLineId]?.[index] ?? 0,
              }))
              .filter(allocation => allocation.quantity > 0),
          })));
        });
      }
      setSetupFailures(failures);
      await confirmCollectionTotal(placedOrder.id);
      refresh();
    } catch (err) {
      if (orderCreated) {
        setCollectionSetupError(err instanceof Error
          ? `The order was saved, but collection setup could not finish: ${err.message}`
          : 'The order was saved, but collection setup could not finish. Retry confirming the total before collecting payment.');
      } else {
        setFormError(err instanceof Error ? err.message : 'Failed to place order');
      }
    } finally {
      setActionLoading(false);
    }
  };

  const handleInitiateCollection = async () => {
    if (!collectionOrder) return;
    if (!collectionReady) {
      setFormError('Confirm the saved order total before starting collection.');
      return;
    }
    if (!orderForm.paymentMethod) {
      setFormError('Choose a payment method to continue.');
      return;
    }
    const paymentChannel = orderForm.paymentMethod === 'card' ? 'card' : 'mobile_money';
    const selectedPartner = collectionPartners.find(partner => partner.code === collectionForm.partnerCode);
    if (orderForm.paymentMethod === 'mobile_money' && !selectedPartner) {
      setFormError('Choose an active mobile-money paypartner.');
      return;
    }
    if (!usesHostedCardCheckout && !selectedPartner) {
      setFormError('Choose an active paypartner for this card payment.');
      return;
    }
    if (!usesHostedCardCheckout && !collectionForm.accountNumber.trim()) {
      setFormError(orderForm.paymentMethod === 'card'
        ? 'Enter the customer card number.'
        : 'Enter the customer mobile-money account number.');
      return;
    }
    if (orderForm.paymentMethod === 'card' && selectedPartner
      && (!collectionForm.accountName.trim()
        || !collectionForm.expiryMonth
        || !collectionForm.expiryYear
        || !collectionForm.cvv.trim())) {
      setFormError('Complete the cardholder name, expiry date, and security code.');
      return;
    }
    if (orderForm.paymentMethod === 'card' && selectedPartner) {
      const expiryMonth = Number(collectionForm.expiryMonth);
      const expiryYear = Number(collectionForm.expiryYear);
      const securityCode = collectionForm.cvv.trim();
      const currentDate = new Date();
      const currentYear = currentDate.getFullYear() % 100;
      const currentMonth = currentDate.getMonth() + 1;
      if (!Number.isInteger(expiryMonth) || expiryMonth < 1 || expiryMonth > 12
        || !Number.isInteger(expiryYear) || expiryYear < currentYear || expiryYear > 99
        || (expiryYear === currentYear && expiryMonth < currentMonth)
        || !/^\d{3,4}$/.test(securityCode)) {
        setFormError('Enter a valid card expiry date and a 3- or 4-digit security code.');
        return;
      }
    }
    if (usesHostedCardCheckout && !collectionForm.email.trim()) {
      setFormError('Enter the customer email to continue to secure card checkout.');
      return;
    }

    setActionLoading(true);
    setFormError(null);
    setCollectionStatusError(null);
    setCollectionResult(null);
    setCollectionOrder(current => current ? { ...current, latestPaymentStatus: null } : current);
    try {
      await ordersApi.setPaymentDetails(collectionOrder.id, {
        customerPhone: orderForm.customerPhone.trim() || undefined,
        paymentMethod: orderForm.paymentMethod,
      });
      const payment = await paymentsApi.initiate(collectionOrder.id, {
        channel: paymentChannel,
        partnerCode: selectedPartner?.code,
        accountNumber: collectionForm.accountNumber.trim() || undefined,
        accountName: collectionForm.accountName.trim() || undefined,
        email: collectionForm.email.trim() || undefined,
        narration: `Order ${collectionOrder.orderNumber}`,
        expiryDateMonth: Number(collectionForm.expiryMonth) || 0,
        expiryDateYear: Number(collectionForm.expiryYear) || 0,
        cvv: collectionForm.cvv || undefined,
      });
      setCollectionResult(payment);
      setCollectionForm(current => ({
        ...current,
        accountNumber: '',
        accountName: '',
        expiryMonth: '',
        expiryYear: '',
        cvv: '',
      }));
      if (payment.status.toLowerCase() === 'successful') {
        setCollectionOrder(current => current ? {
          ...current,
          paymentStatus: 'Paid',
          latestPaymentStatus: 'Succeeded',
        } : current);
        refresh();
      }
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not initiate collection.');
    } finally {
      setActionLoading(false);
    }
  };

  const handleRecordManualPayment = async () => {
    if (!collectionOrder) return;
    if (!collectionReady) {
      setFormError('Confirm the saved order total before recording payment.');
      return;
    }
    if (!orderForm.paymentMethod || !isManualPaymentMethod) {
      setFormError('Choose cash or bank transfer to record a manual payment.');
      return;
    }
    if (orderForm.paymentMethod === 'bank_transfer' && !manualPaymentReference.trim()) {
      setFormError('Enter the bank reference after verifying the funds were received.');
      return;
    }

    setActionLoading(true);
    setFormError(null);
    setManualPaymentMessage(null);
    try {
      await ordersApi.setPaymentDetails(collectionOrder.id, {
        customerPhone: orderForm.customerPhone.trim() || undefined,
        paymentMethod: orderForm.paymentMethod,
      });
      const result = await paymentsApi.recordManualOrderPayment(collectionOrder.id, {
        idempotencyKey: crypto.randomUUID(),
        amount: collectionOrder.total,
        paymentMethod: orderForm.paymentMethod === 'bank_transfer' ? 'bank_transfer' : 'cash',
        reference: manualPaymentReference.trim() || undefined,
      });
      setCollectionOrder(current => current ? {
        ...current,
        paymentStatus: 'Paid',
        latestPaymentStatus: 'Succeeded',
      } : current);
      setManualPaymentMessage(result.accountingPending
        ? `Payment recorded, but its Finance journal is pending: ${result.error || 'check Finance reconciliation.'}`
        : 'Payment recorded. The Finance journal follows the tenant posting policy.');
      refresh();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not record the manual payment.');
    } finally {
      setActionLoading(false);
    }
  };

  const closeNewOrder = () => {
    setShowCreate(false);
    setCollectionOrder(null);
    setCollectionResult(null);
    setCollectionStatusError(null);
    setCollectionReady(false);
    setCollectionSetupError(null);
    setSetupFailures([]);
    setFormError(null);
    setManualPaymentReference('');
    setManualPaymentMessage(null);
    setPromotionCode('');
    setAdjustmentType(null);
    setTipAmount('');
    setDiscountAmount('');
    setDiscountReason('');
    setCompStaffId('');
    setCompReason('');
    setOrderForm({ fulfillmentType: '', channel: '', customerName: '', customerPhone: '', paymentMethod: '', diningTableId: '' });
    setDeliveryAddress({ street: '', city: '', region: '', postalCode: '', country: '', notes: '' });
    setOrderLines([createOrderLineDraft()]);
    setSplitPlan(null);
    setCollectionForm({
      partnerCode: '', accountNumber: '', accountName: '', email: '',
      expiryMonth: '', expiryYear: '', cvv: '',
    });
  };

  const handleRetryCollectionTotal = async () => {
    if (!collectionOrder) return;
    setActionLoading(true);
    try {
      await confirmCollectionTotal(collectionOrder.id);
    } finally {
      setActionLoading(false);
    }
  };

  const openNewOrder = () => {
    closeNewOrder();
    setShowCreate(true);
  };

  const handleStatusUpdate = async (orderId: string, newStatus: string) => {
    setActionLoading(true);
    try {
      await ordersApi.updateStatus(orderId, newStatus);
      setSuccessMsg(`Order status updated to ${newStatus}`);
      setTimeout(() => setSuccessMsg(null), 3000);
      refresh();
      if (selectedOrder === orderId) loadOrderDetail(orderId);
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Failed to update status');
    } finally {
      setActionLoading(false);
    }
  };

  const handleCancelOrder = async (orderId: string) => {
    const reason = await promptAction('Add a short reason so the cancellation is clear in the order history.', { inputLabel: 'Order cancellation reason', title: 'Cancel order', confirmLabel: 'Cancel order', placeholder: 'Cancellation reason', required: true });
    if (!reason) return;
    setActionLoading(true);
    try {
      await ordersApi.cancel(orderId, reason);
      setSuccessMsg('Order cancelled');
      setTimeout(() => setSuccessMsg(null), 3000);
      refresh();
      if (selectedOrder === orderId) setSelectedOrder(null);
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Failed to cancel order');
    } finally {
      setActionLoading(false);
    }
  };

  const loadOrderDetail = async (id: string) => {
    setSelectedOrder(id);
    setDetailLoading(true);
    setVoidLineId(null);
    setVoidReason('');
    setAddMenuItemId('');
    setAddQty('1');
    setReceipt(null);
    try {
      const detail = await ordersApi.get(id);
      setOrderDetail(detail);
    } catch (err) {
      setOrderDetail(null);
      setFormError(err instanceof Error ? err.message : 'Could not load order details.');
    }
    finally { setDetailLoading(false); }
  };

  const handleViewReceipt = async () => {
    if (!orderDetail) return;
    setActionLoading(true); setFormError(null);
    try {
      const r = await ordersApi.getReceipt(orderDetail.id);
      setReceipt(r);
    } catch (err) { setFormError(err instanceof Error ? err.message : 'Failed to load receipt'); }
    finally { setActionLoading(false); }
  };

  const handleRedeemGiftCard = async () => {
    if (!orderDetail || !giftCardCode.trim()) return;
    setActionLoading(true);
    setFormError(null);
    setSuccessMsg(null);
    try {
      const result = await giftCardsApi.redeem(giftCardCode.trim(), orderDetail.total, orderDetail.id);
      const updated = await ordersApi.get(orderDetail.id);
      setOrderDetail(updated);
      setGiftCardCode('');
      setSuccessMsg(result.remainingBalance > 0
        ? `Gift card applied. Remaining gift card balance: ${formatMoney(result.remainingBalance)}.`
        : 'Gift card applied. The order is paid.');
      refresh();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not apply the gift card to this order.');
    } finally {
      setActionLoading(false);
    }
  };

  const handleRedeemLoyaltyReward = async () => {
    if (!orderDetail || !loyaltyAccountId.trim()) return;
    setActionLoading(true);
    setFormError(null);
    setSuccessMsg(null);
    try {
      const result = await loyaltyApi.redeemPoints(loyaltyAccountId.trim(), orderDetail.id);
      setOrderDetail(await ordersApi.get(orderDetail.id));
      setLoyaltyAccountId('');
      setSuccessMsg(`Redeemed ${result.pointsRedeemed} loyalty points for a ${formatMoney(result.rewardAmount)} order reward.`);
      refresh();
    } catch (err) {
      setFormError(err instanceof Error ? err.message : 'Could not apply loyalty points to this order.');
    } finally {
      setActionLoading(false);
    }
  };

  const handleAddLineToOrder = async () => {
    if (!orderDetail || !addMenuItemId) return;
    const qty = parseInt(addQty, 10) || 1;
    setActionLoading(true); setFormError(null);
    try {
      await ordersApi.addLine(orderDetail.id, addMenuItemId, qty);
      setSuccessMsg('Line added to order'); setTimeout(() => setSuccessMsg(null), 3000);
      setAddMenuItemId(''); setAddQty('1');
      await loadOrderDetail(orderDetail.id); refresh();
    } catch (err) { setFormError(err instanceof Error ? err.message : 'Failed to add line (order may not be editable)'); }
    finally { setActionLoading(false); }
  };

  const handleVoidLine = async (lineId: string) => {
    if (!orderDetail || !voidReason.trim()) { setFormError('Enter a void reason'); return; }
    setActionLoading(true); setFormError(null);
    try {
      await ordersApi.voidLine(orderDetail.id, lineId, voidReason.trim());
      setSuccessMsg('Line voided'); setTimeout(() => setSuccessMsg(null), 3000);
      setVoidLineId(null); setVoidReason('');
      await loadOrderDetail(orderDetail.id); refresh();
    } catch (err) { setFormError(err instanceof Error ? err.message : 'Failed to void line'); }
    finally { setActionLoading(false); }
  };

  const addLine = () => {
    const line = createOrderLineDraft();
    setOrderLines(current => [...current, line]);
    setSplitPlan(current => {
      if (!current || current.mode !== 'itemized') return current;
      return {
        ...current,
        allocations: {
          ...current.allocations,
          [line.id]: Array.from({ length: current.count }, (_, index) => index === 0 ? 1 : 0),
        },
      };
    });
  };
  const removeLine = (lineId: string) => setOrderLines(current => current.filter(line => line.id !== lineId));
  const updateLine = (lineId: string, field: 'menuItemId' | 'quantity' | 'notes', value: string | number) => {
    setOrderLines(current => current.map(line => line.id === lineId ? { ...line, [field]: value } : line));
    if (field === 'quantity' && typeof value === 'number') {
      setSplitPlan(current => {
        if (!current || current.mode !== 'itemized') return current;
        const quantity = Math.max(1, value);
        const each = Math.floor(quantity / current.count);
        const remainder = quantity % current.count;
        return {
          ...current,
          allocations: {
            ...current.allocations,
            [lineId]: Array.from({ length: current.count }, (_, index) => each + (index < remainder ? 1 : 0)),
          },
        };
      });
    }
  };

  if (workflowOptionsLoading) return <LoadingSpinner message="Loading order setup..." />;
  if (workflowOptionsError) return <ErrorBanner error={workflowOptionsError} onRetry={refreshWorkflowOptions} />;
  if (!workflowOptions) return <ErrorBanner error="Order setup options are unavailable." onRetry={refreshWorkflowOptions} />;
  if (loading) return <LoadingSpinner message="Loading orders..." />;
  if (error) return <ErrorBanner error={error} onRetry={refresh} />;

  const allMenuItems = menuItems ?? [];
  const draftSubtotal = orderLines.reduce((total, line) => {
    const item = allMenuItems.find(menuItem => menuItem.id === line.menuItemId);
    return total + (item?.price ?? 0) * line.quantity;
  }, 0);

  return (
    <div className="orders-surface space-y-6 text-[#243a31]">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="text-3xl font-bold tracking-tight text-[#173c32]">Orders</h1>
          <p className="mt-1 max-w-[65ch] text-sm text-[#52645c]">Follow each ticket from the first service stop to handoff.</p>
        </div>
        <label className="flex flex-wrap items-center gap-3 text-sm font-medium text-[#354b40]">
          Venue
          <VenueSelector value={venueId} onChange={id => {
            setVenueId(id);
            setOrderForm(current => ({ ...current, diningTableId: '' }));
            setOrderLines([createOrderLineDraft()]);
            setSplitPlan(null);
          }} />
        </label>
      </header>

      {successMsg && <div className="bg-green-50 text-green-700 text-sm p-3 rounded-lg">{successMsg}</div>}
      {formError && <div role="alert" className="bg-red-50 text-red-600 text-sm p-3 rounded-lg">{formError}</div>}

      <div className="grid grid-cols-1 overflow-hidden rounded-lg bg-[#173c32] text-[#fffdf5] min-[420px]:grid-cols-3">
        <div className="px-5 py-4 min-[420px]:border-r min-[420px]:border-[#ffffff]/15"><p className="text-sm text-[#d3dfd5]">Active orders</p><p className="mt-1 text-2xl font-semibold tabular-nums">{activeCount}</p></div>
        <div className="border-t border-[#ffffff]/15 px-5 py-4 min-[420px]:border-r min-[420px]:border-t-0"><p className="text-sm text-[#d3dfd5]">Order value in view</p><p className="mt-1 text-2xl font-semibold tabular-nums">{formatMoney(totalRevenue)}</p></div>
        <div className="border-t border-[#ffffff]/15 px-5 py-4 min-[420px]:border-t-0"><p className="text-sm text-[#d3dfd5]">Orders in view</p><p className="mt-1 text-2xl font-semibold tabular-nums">{filtered.length}</p></div>
      </div>

      <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-4">
        <div className="flex w-full flex-col gap-3 sm:flex-row sm:items-center sm:flex-1">
          <div className="relative w-full max-w-sm flex-1">
            <Search size={18} className="absolute left-3 top-1/2 -translate-y-1/2 text-gray-400" />
            <input value={search} onChange={e => setSearch(e.target.value)} placeholder="Search orders..." className="input-field pl-10"  aria-label="Search orders..."/>
          </div>
          <select value={statusFilter} onChange={e => setStatusFilter(e.target.value)} className="input-field w-full sm:w-auto" aria-label="Status Filter">
            <option value="">All Status</option>
            {workflowOptions.statuses.map(status => <option key={status} value={status}>{status}</option>)}
          </select>
        </div>
        <button onClick={openNewOrder} className="self-stretch rounded-md bg-[#f3c84b] px-4 py-2.5 font-semibold text-[#30250b] transition-colors hover:bg-[#e8b92e] focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#173c32] sm:self-auto"><Plus size={18} className="mr-2 inline" /> New order</button>
      </div>

      {filtered.length === 0 ? (
        <EmptyState title="No orders found" description="Orders will appear here when customers place orders" />
      ) : (
        <div className="overflow-x-auto rounded-lg border border-[#d8ded5] bg-white">
          <table className="w-full min-w-[820px]">
            <thead><tr className="border-b border-[#d8ded5] bg-[#e9ede5]">
              <th className="px-5 py-3 text-left text-xs font-semibold uppercase tracking-wide text-[#40564a]">Order</th>
              <th className="px-5 py-3 text-left text-xs font-semibold uppercase tracking-wide text-[#40564a]">Type</th>
              <th className="px-5 py-3 text-left text-xs font-semibold uppercase tracking-wide text-[#40564a]">Service stop</th>
              <th className="px-5 py-3 text-right text-xs font-semibold uppercase tracking-wide text-[#40564a]">Total</th>
              <th className="px-5 py-3 text-right text-xs font-semibold uppercase tracking-wide text-[#40564a]">Placed</th>
              <th className="px-5 py-3"></th>
            </tr></thead>
            <tbody className="divide-y divide-[#e7e9e2]">
              {filtered.map(o => (
                <tr key={o.id} className="cursor-pointer transition-colors hover:bg-[#f7f5eb]" onClick={() => loadOrderDetail(o.id)}>
                  <td className="px-5 py-4 font-semibold text-[#173c32]">
                    <div className="tabular-nums">#{o.orderNumber}</div>
                    <div className="mt-1 text-xs font-normal text-[#52645c]">
                      {o.customerName || 'Customer'}{o.customerPhone ? ` · ${o.customerPhone}` : ''}
                    </div>
                  </td>
                  <td className="px-5 py-4"><span className={`badge ${typeBadge[o.fulfillmentType] ?? 'bg-[#e6e9e1] text-[#35463a]'}`}>{o.fulfillmentType}</span></td>
                  <td className="px-5 py-4">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className={`badge ${statusBadge[o.status] ?? 'bg-[#e6e9e1] text-[#35463a]'}`}>{o.status}</span>
                      <OrderRouteStrip status={o.status} fulfillmentType={o.fulfillmentType} />
                    </div>
                  </td>
                  <td className="px-5 py-4 text-right font-semibold tabular-nums text-[#173c32]">{formatMoney(o.total)}</td>
                  <td className="px-5 py-4 text-right text-sm tabular-nums text-[#52645c]">{new Date(o.placedAt).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}</td>
                  <td className="px-5 py-4">
                    <div className="flex gap-1" onClick={e => e.stopPropagation()}>
                      {(statusTransitions[o.status] ?? []).filter(s => s !== 'Cancelled').map(next => (
                        <button key={next} onClick={() => handleStatusUpdate(o.id, next)} disabled={actionLoading} className="btn-ghost text-xs py-1">{next}</button>
                      ))}
                      {(statusTransitions[o.status] ?? []).includes('Cancelled') && (
                        <button onClick={() => handleCancelOrder(o.id)} disabled={actionLoading} className="btn-ghost text-xs py-1 text-red-600">Cancel</button>
                      )}
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {/* Order Detail Modal */}
      {selectedOrder && orderDetail && (
        <Modal onClose={() => { setSelectedOrder(null); setOrderDetail(null); setReceipt(null); }} title={`Order #${orderDetail.orderNumber}`}>
          {detailLoading ? <LoadingSpinner message="Loading..." /> : (
            <div className="space-y-5">
              <section className="rounded-lg border border-[#d8ded5] bg-[#f7f5eb] p-4">
                <div className="flex flex-wrap items-start justify-between gap-4">
                  <div>
                    <div className="flex flex-wrap items-center gap-2">
                      <span className={`badge ${statusBadge[orderDetail.status] ?? 'bg-[#e6e9e1] text-[#35463a]'}`}>{orderDetail.status}</span>
                      <span className={`badge ${typeBadge[orderDetail.fulfillmentType] ?? 'bg-[#e6e9e1] text-[#35463a]'}`}>{orderDetail.fulfillmentType}</span>
                      <OrderRouteStrip status={orderDetail.status} fulfillmentType={orderDetail.fulfillmentType} />
                    </div>
                    <p className="mt-3 text-sm text-[#40564a]">{orderDetail.channel} · Payment {orderDetail.paymentStatus}</p>
                    <p className="mt-1 text-sm text-[#40564a]">
                      {orderDetail.customerName || 'Guest'}{orderDetail.customerPhone ? ` · ${orderDetail.customerPhone}` : ''}
                      {orderDetail.paymentMethod ? ` · ${orderDetail.paymentMethod.replace('_', ' ')}` : ''}
                    </p>
                  </div>
                  <button type="button" className="btn-secondary text-sm" onClick={() => void handleViewReceipt()} disabled={actionLoading}>View receipt</button>
                </div>
              </section>

              <div>
                <h4 className="mb-2 text-base font-semibold text-[#173c32]">Items</h4>
                <div className="space-y-2">
                  {orderDetail.lines.map((l) => (
                    <div key={l.id} className={`rounded-md border p-3 text-sm ${l.isVoided ? 'border-[#f0c6bc] bg-[#fff1ec] opacity-80' : 'border-[#e1e5dd] bg-white'}`}>
                      <div className="flex justify-between gap-2">
                        <span>{l.quantity}x {l.menuItemNameSnapshot} {l.isVoided && <span className="text-red-700 text-xs font-medium">(voided{l.voidReason ? `: ${l.voidReason}` : ''})</span>}</span>
                        <span className="font-medium">{formatMoney(l.lineTotal)}</span>
                      </div>
                      {!l.isVoided && workflowOptions.lineMutableStatuses.includes(orderDetail.status) && (
                        <div className="mt-2">
                          {voidLineId === l.id ? (
                            <div className="flex flex-wrap gap-2 items-center">
                              <input className="input-field flex-1 min-w-[160px]" placeholder="Void reason" value={voidReason} onChange={e => setVoidReason(e.target.value)}  aria-label="Void reason"/>
                              <button className="btn-secondary text-xs" disabled={actionLoading} onClick={() => void handleVoidLine(l.id)}>Confirm void</button>
                              <button className="btn-ghost text-xs" onClick={() => { setVoidLineId(null); setVoidReason(''); }}>Cancel</button>
                            </div>
                          ) : (
                            <button className="text-xs text-red-600 hover:underline" onClick={() => { setVoidLineId(l.id); setVoidReason(''); }}>Void line</button>
                          )}
                        </div>
                      )}
                    </div>
                  ))}
                </div>
              </div>

              {workflowOptions.lineMutableStatuses.includes(orderDetail.status) && (
                <section className="rounded-lg border border-gray-200 bg-gray-50 p-3 space-y-2">
                  <h4 className="text-sm font-semibold text-gray-900">Add item to open order</h4>
                  <div className="flex flex-wrap gap-2">
                    <select className="input-field flex-1 min-w-[180px]" value={addMenuItemId} onChange={e => setAddMenuItemId(e.target.value)} aria-label="Add Menu Item ID">
                      <option value="">Select menu item...</option>
                      {allMenuItems.filter(m => m.isAvailable).map(m => <option key={m.id} value={m.id}>{m.name} — {formatMoney(m.price)}</option>)}
                    </select>
                    <input type="number" min={1} className="input-field w-20" value={addQty} onChange={e => setAddQty(e.target.value)}  aria-label="Add Qty"/>
                    <button className="btn-primary text-sm" disabled={actionLoading || !addMenuItemId} onClick={() => void handleAddLineToOrder()}>Add</button>
                  </div>
                </section>
              )}

              <div className="space-y-1 border-t border-[#d8ded5] pt-3 text-sm">
                <div className="flex justify-between"><span className="text-[#52645c]">Subtotal</span><span>{formatMoney(orderDetail.subtotal)}</span></div>
                <div className="flex justify-between"><span className="text-[#52645c]">Tax</span><span>{formatMoney(orderDetail.tax)}</span></div>
                {orderDetail.discountAmount > 0 && <div className="flex justify-between text-[#236246]"><span>Discount{orderDetail.discountReason ? ` — ${orderDetail.discountReason}` : ''}</span><span>−{formatMoney(orderDetail.discountAmount)}</span></div>}
                <div className="flex justify-between"><span className="text-[#52645c]">Tip</span><span>{formatMoney(orderDetail.tipAmount)}</span></div>
                <div className="flex justify-between border-t border-[#d8ded5] pt-2 text-base font-semibold text-[#173c32]"><span>Total</span><span className="tabular-nums">{formatMoney(orderDetail.total)}</span></div>
              </div>
              {hasModule('crm_loyalty_giftcards') && orderDetail.paymentStatus !== 'Paid' && (
                <section className="grid gap-3 rounded-lg border border-gray-200 bg-gray-50 p-3 md:grid-cols-2">
                  <div className="space-y-2">
                    <h4 className="text-sm font-semibold text-gray-900">Pay with a gift card</h4>
                    <p className="text-xs text-gray-600">The card must cover the full remaining order total.</p>
                    <div className="flex flex-wrap gap-2">
                      <input className="input-field min-w-[160px] flex-1" value={giftCardCode}
                        onChange={event => setGiftCardCode(event.target.value)} placeholder="Gift card code" aria-label="Gift card code" />
                      <button type="button" className="btn-primary" disabled={actionLoading || !giftCardCode.trim()}
                        onClick={() => void handleRedeemGiftCard()}>Apply</button>
                    </div>
                  </div>
                  <div className="space-y-2">
                    <h4 className="text-sm font-semibold text-gray-900">Redeem loyalty points</h4>
                    <p className="text-xs text-gray-600">Enter the enrolled account ID. The configured reward is applied as the order discount.</p>
                    <div className="flex flex-wrap gap-2">
                      <input className="input-field min-w-[160px] flex-1" value={loyaltyAccountId}
                        onChange={event => setLoyaltyAccountId(event.target.value)} placeholder="Loyalty account ID" aria-label="Loyalty account ID" />
                      <button type="button" className="btn-primary" disabled={actionLoading || !loyaltyAccountId.trim()}
                        onClick={() => void handleRedeemLoyaltyReward()}>Redeem</button>
                    </div>
                  </div>
                </section>
              )}
              {orderDetail.paymentStatus !== 'Paid' && orderDetail.discountReason && (
                <p className="text-xs text-gray-500">A discount is already applied to this order{orderDetail.discountReason.startsWith('Promo:') ? ' (promotion redeemed)' : ''}.</p>
              )}

              {receipt && (
                <section className="rounded-lg border border-gray-200 bg-white p-4 space-y-2">
                  <div className="flex justify-between items-center">
                    <h4 className="text-sm font-semibold text-gray-900">Receipt · #{receipt.orderNumber}</h4>
                    <button className="btn-ghost text-xs" onClick={() => setReceipt(null)}>Close</button>
                  </div>
                  <div className="text-xs text-gray-500">Placed {new Date(receipt.placedAt).toLocaleString()} · Payment: {receipt.paymentStatus}{receipt.paymentMethod ? ` · ${receipt.paymentMethod.replace('_', ' ')}` : ''}{receipt.customerName ? ` · ${receipt.customerName}` : ''}{receipt.customerPhone ? ` · ${receipt.customerPhone}` : ''}</div>
                  <div className="divide-y divide-gray-100 text-sm">
                    {receipt.lines.map((l, i) => (
                      <div key={i} className="flex justify-between py-1"><span>{l.quantity}x {l.menuItemNameSnapshot}</span><span>{formatMoney(l.lineTotal)}</span></div>
                    ))}
                  </div>
                  <div className="border-t pt-2 space-y-1 text-sm">
                    <div className="flex justify-between"><span>Subtotal</span><span>{formatMoney(receipt.subtotal)}</span></div>
                    <div className="flex justify-between"><span>Tax</span><span>{formatMoney(receipt.tax)}</span></div>
                    {receipt.discountAmount > 0 && <div className="flex justify-between text-green-700"><span>Discount</span><span>−{formatMoney(receipt.discountAmount)}</span></div>}
                    <div className="flex justify-between"><span>Tip</span><span>{formatMoney(receipt.tipAmount)}</span></div>
                    <div className="flex justify-between font-semibold"><span>Total</span><span>{formatMoney(receipt.total)}</span></div>
                  </div>
                </section>
              )}

              <OrderSplitsPanel order={orderDetail} currencyCode={workflowOptions.currencyCode} />
            </div>
          )}
        </Modal>
      )}

      {/* New Order Modal */}
      {showCreate && (
        <Modal
          wide
          onClose={() => { if (!actionLoading) closeNewOrder(); }}
          title={collectionOrder ? `Collect payment · #${collectionOrder.orderNumber}` : 'New Order'}
        >
          {collectionOrder && (
            <div className="mb-4 space-y-3">
              <PaymentDetailsStep
                total={collectionOrder.total}
                ready={collectionReady}
                paymentMethod={orderForm.paymentMethod}
                customerPhone={orderForm.customerPhone}
                locked={(!!collectionResult && !collectionAttemptFailed) || collectionOrder.paymentStatus === 'Paid'}
                formatMoney={formatMoney}
                onPaymentMethodChange={value => {
                  setOrderForm(current => ({ ...current, paymentMethod: value }));
                  setCollectionResult(null);
                  setCollectionOrder(current => current ? { ...current, latestPaymentStatus: null } : current);
                  setCollectionForm({
                    partnerCode: '', accountNumber: '', accountName: '', email: '',
                    expiryMonth: '', expiryYear: '', cvv: '',
                  });
                  setFormError(null);
                }}
                onCustomerPhoneChange={value => setOrderForm(current => ({ ...current, customerPhone: value }))}
              />
              <CollectionSetupNotices
                failures={setupFailures}
                error={collectionSetupError}
                ready={collectionReady}
                busy={actionLoading}
                onRetry={() => void handleRetryCollectionTotal()}
              />
            </div>
          )}
          {collectionOrder && !orderForm.paymentMethod ? (
            <div className="space-y-4">
              <p className="text-sm text-[#52645c]">
                Order #{collectionOrder.orderNumber} is saved. Choose a method above to continue to provider details or record a verified manual payment.
              </p>
              {formError && <p role="alert" className="rounded-md bg-[#fff1ec] p-3 text-sm text-[#8b3022]">{formError}</p>}
              <div className="flex justify-end">
                <button type="button" onClick={closeNewOrder} disabled={actionLoading} className="btn-secondary">Close</button>
              </div>
            </div>
          ) : collectionOrder && !isManualPaymentMethod ? (
            <div className="space-y-4">
              <p className="text-sm text-[#52645c]">
                Order #{collectionOrder.orderNumber} has been created. It stays unpaid until the tenant&apos;s provider confirms this collection.
              </p>

              {formError && <p role="alert" className="rounded-md bg-red-50 p-3 text-sm text-red-800">{formError}</p>}
              {collectionOptionsLoading && <p role="status" className="text-sm text-gray-600">Loading tenant payment providers…</p>}
              {collectionOptionsError && (
                <div role="alert" className="flex flex-wrap items-center justify-between gap-3 rounded-md bg-[#fff1ec] p-3 text-sm text-[#8b3022]">
                  <p>Could not load tenant payment providers: {collectionOptionsError}</p>
                  <button type="button" className="btn-secondary text-sm" onClick={refreshCollectionOptions}>Retry providers</button>
                </div>
              )}
              {!collectionOptionsLoading && !collectionOptionsError && !canCollectPaymentMethod && (
                <p role="alert" className="rounded-md bg-amber-50 p-3 text-sm text-amber-900">
                  The configured tenant provider does not support this payment method. Choose another method or configure a provider in Integrations.
                </p>
              )}

              {collectionResult && collectionAttemptFailed && (
                <div role="alert" className="rounded-md bg-red-50 p-3 text-sm text-red-800">
                  The provider did not complete the collection ({collectionOrder.latestPaymentStatus}). Re-enter the payment details to try again.
                </div>
              )}
              {collectionResult && !collectionAttemptFailed && (
                <div role="status" className={`rounded-md p-3 text-sm ${collectionOrder.paymentStatus === 'Paid' ? 'bg-green-50 text-green-800' : 'bg-blue-50 text-blue-900'}`}>
                  {collectionOrder.paymentStatus === 'Paid'
                    ? 'Payment confirmed by the provider.'
                    : 'Collection started. Approve the payment prompt or continue with the secure provider checkout; this order will update after confirmation.'}
                </div>
              )}
              {collectionStatusError && <p role="alert" className="text-sm text-red-700">Could not refresh payment status: {collectionStatusError}</p>}

              {collectionResult?.clientSecret && !collectionAttemptFailed && (
                <a href={collectionResult.clientSecret} target="_blank" rel="noreferrer" className="control-link text-sm font-medium text-blue-700 underline underline-offset-2">
                  Continue to secure provider checkout
                </a>
              )}
              {collectionResult?.redirectHtml && !collectionAttemptFailed && (
                <iframe
                  title="Secure payment verification"
                  sandbox="allow-forms allow-scripts allow-top-navigation-by-user-activation"
                  srcDoc={collectionResult.redirectHtml}
                  className="h-72 w-full rounded-md border"
                />
              )}

              {(!collectionResult || collectionAttemptFailed) && (
                <>
                  {!usesHostedCardCheckout && (
                    <>
                      <label className="block text-sm font-medium text-gray-700">
                        Paypartner
                        <select
                          required
                          className="input-field mt-1"
                          value={collectionForm.partnerCode}
                          onChange={event => setCollectionForm(current => ({ ...current, partnerCode: event.target.value }))}
                          disabled={collectionOptionsLoading || !!collectionOptionsError || collectionPartners.length === 0}
                        >
                          <option value="">Choose paypartner…</option>
                          {collectionPartners.map(partner => (
                            <option key={partner.code} value={partner.code}>{partner.name || partner.code}</option>
                          ))}
                        </select>
                      </label>
                      <label className="block text-sm font-medium text-gray-700">
                        {orderForm.paymentMethod === 'card' ? 'Card number' : 'Customer account number'}
                        <input
                          required
                          type={orderForm.paymentMethod === 'card' ? 'text' : 'tel'}
                          inputMode={orderForm.paymentMethod === 'card' ? 'numeric' : 'tel'}
                          autoComplete={orderForm.paymentMethod === 'card' ? 'cc-number' : 'tel'}
                          className="input-field mt-1"
                          value={collectionForm.accountNumber}
                          onChange={event => setCollectionForm(current => ({ ...current, accountNumber: event.target.value }))}
                        />
                      </label>
                    </>
                  )}
                  {orderForm.paymentMethod === 'card' && selectedCollectionPartner && (
                    <>
                      <label className="block text-sm font-medium text-gray-700">
                        Name on card
                        <input required autoComplete="cc-name" className="input-field mt-1" value={collectionForm.accountName} onChange={event => setCollectionForm(current => ({ ...current, accountName: event.target.value }))} />
                      </label>
                      <div className="grid grid-cols-3 gap-3">
                        <label className="block text-sm font-medium text-gray-700">
                          Expiry month
                          <input required type="number" min="1" max="12" autoComplete="cc-exp-month" className="input-field mt-1" value={collectionForm.expiryMonth} onChange={event => setCollectionForm(current => ({ ...current, expiryMonth: event.target.value }))} />
                        </label>
                        <label className="block text-sm font-medium text-gray-700">
                          Expiry year (YY)
                          <input required type="number" min="0" max="99" autoComplete="cc-exp-year" className="input-field mt-1" value={collectionForm.expiryYear} onChange={event => setCollectionForm(current => ({ ...current, expiryYear: event.target.value }))} />
                        </label>
                        <label className="block text-sm font-medium text-gray-700">
                          CVV
                          <input required type="password" inputMode="numeric" autoComplete="cc-csc" maxLength={4} className="input-field mt-1" value={collectionForm.cvv} onChange={event => setCollectionForm(current => ({ ...current, cvv: event.target.value }))} />
                        </label>
                      </div>
                    </>
                  )}
                  {(usesHostedCardCheckout || collectionOptions?.provider === 'Paystack') && (
                    <label className="block text-sm font-medium text-gray-700">
                      Customer email{usesHostedCardCheckout || orderForm.paymentMethod === 'mobile_money' ? ' (required)' : ' (optional)'}
                      <input
                        type="email"
                        required={usesHostedCardCheckout || orderForm.paymentMethod === 'mobile_money'}
                        autoComplete="email"
                        className="input-field mt-1"
                        value={collectionForm.email}
                        onChange={event => setCollectionForm(current => ({ ...current, email: event.target.value }))}
                      />
                    </label>
                  )}
                  {usesHostedCardCheckout && (
                    <p className="text-xs text-gray-600">Card details are entered on the provider&apos;s secure checkout page, not stored by this app.</p>
                  )}
                  {orderForm.paymentMethod === 'card' && selectedCollectionPartner && (
                    <p className="text-xs text-gray-600">Card details are sent to the configured tenant provider to initiate payment and are not stored by this app.</p>
                  )}
                  <div className="flex justify-end gap-3 pt-2">
                    <button type="button" onClick={closeNewOrder} disabled={actionLoading} className="btn-secondary">Close</button>
                    <button
                      type="button"
                      onClick={() => void handleInitiateCollection()}
                      disabled={actionLoading || !collectionReady || collectionOptionsLoading || !!collectionOptionsError || !canCollectPaymentMethod}
                      className="btn-primary"
                    >
                      {actionLoading ? 'Starting collection…' : collectionAttemptFailed ? 'Retry collection' : 'Initiate collection'}
                    </button>
                  </div>
                </>
              )}
              {collectionResult && !collectionAttemptFailed && (
                <div className="flex justify-end pt-2">
                  <button type="button" onClick={closeNewOrder} disabled={actionLoading} className="btn-secondary">Close</button>
                </div>
              )}
            </div>
          ) : collectionOrder ? (
            <div className="space-y-4">
              <p className="text-sm text-gray-600">
                Order #{collectionOrder.orderNumber} stays unpaid until you record cash received or verify the bank transfer.
              </p>
              {orderForm.paymentMethod === 'bank_transfer' && (
                <label className="block text-sm font-medium text-gray-700">
                  Verified bank reference
                  <input
                    required
                    maxLength={120}
                    className="input-field mt-1"
                    value={manualPaymentReference}
                    onChange={event => setManualPaymentReference(event.target.value)}
                  />
                </label>
              )}
              {formError && <p role="alert" className="rounded-md bg-red-50 p-3 text-sm text-red-800">{formError}</p>}
              {manualPaymentMessage && <p role="status" className="rounded-md bg-green-50 p-3 text-sm text-green-800">{manualPaymentMessage}</p>}
              <div className="flex justify-end gap-3 pt-2">
                <button type="button" onClick={closeNewOrder} className="btn-secondary">Close</button>
                {collectionOrder.paymentStatus !== 'Paid' && (
                  <button
                    type="button"
                    onClick={() => void handleRecordManualPayment()}
                    disabled={!collectionReady || actionLoading || (orderForm.paymentMethod === 'bank_transfer' && !manualPaymentReference.trim())}
                    className="btn-primary"
                  >
                    {actionLoading ? 'Recording…' : orderForm.paymentMethod === 'cash' ? 'Confirm cash received' : 'Confirm verified bank payment'}
                  </button>
                )}
              </div>
            </div>
          ) : (
          <div className="space-y-5">
            {formError && <div role="alert" className="rounded-md border border-[#efc5bb] bg-[#fff1ec] p-3 text-sm text-[#8b3022]">{formError}</div>}
            <section className="space-y-4 rounded-lg border border-[#d8ded5] bg-[#f7f5eb] p-4">
              <h3 className="text-base font-semibold text-[#173c32]">Build the ticket</h3>
              <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
              <div>
                <label className="mb-1.5 block text-sm font-medium text-[#354b40]">Fulfillment
                <select value={fulfillmentType} onChange={e => setOrderForm(current => ({ ...current, fulfillmentType: e.target.value, diningTableId: '' }))} className="input-field">
                  {workflowOptions.fulfillmentTypes.map(type => <option key={type} value={type}>{type}</option>)}
                </select></label>
              </div>
              <div>
                <label className="mb-1.5 block text-sm font-medium text-[#354b40]">Order channel
                <select value={channel} onChange={e => setOrderForm(current => ({ ...current, channel: e.target.value }))} className="input-field">
                  {workflowOptions.channels.map(orderChannel => <option key={orderChannel} value={orderChannel}>{orderChannel}</option>)}
                </select></label>
              </div>
              <div>
                <label className="mb-1.5 block text-sm font-medium text-[#354b40]">Customer name
                <input required maxLength={120} value={orderForm.customerName} onChange={e => setOrderForm(current => ({ ...current, customerName: e.target.value }))} className="input-field" placeholder="Name" /></label>
              </div>
              {fulfillmentType === 'DineIn' && (
                <div>
                  <label className="mb-1.5 block text-sm font-medium text-[#354b40]">Table <span className="font-normal text-[#52645c]">(optional)</span>
                  <select
                    value={orderForm.diningTableId}
                    onChange={e => setOrderForm(current => ({ ...current, diningTableId: e.target.value }))}
                    className="input-field"
                    disabled={tablesLoading || !!tablesError || !(diningTables ?? []).some(table => table.status === 'Available')}
                  >
                    <option value="">No table assigned</option>
                    {(diningTables ?? []).filter(table => table.status === 'Available').map(table => (
                      <option key={table.id} value={table.id}>{table.label} · {table.seatCapacity} seats</option>
                    ))}
                  </select></label>
                  <p className="mt-1 text-xs text-[#52645c]">Leave blank to place without assigning a table.</p>
                  {tablesError && <p role="alert" className="mt-1 text-xs text-[#8b3022]">Could not load tables: {tablesError}. You can still place this order without a table.</p>}
                  {!tablesLoading && !tablesError && !(diningTables ?? []).some(table => table.status === 'Available') && (
                    <p className="mt-1 text-xs text-[#52645c]">No tables are available. You can still place without one.</p>
                  )}
                </div>
              )}
              </div>

            {fulfillmentType === 'Delivery' && (
              <fieldset className="space-y-3 border-t border-[#d8ded5] pt-4">
                <legend className="text-sm font-semibold text-[#354b40]">Delivery address</legend>
                <input
                  required
                  aria-label="Street address"
                  className="input-field w-full"
                  placeholder="Street address"
                  value={deliveryAddress.street}
                  onChange={e => setDeliveryAddress({ ...deliveryAddress, street: e.target.value })}
                />
                <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                  <input aria-label="City" className="input-field" placeholder="City" value={deliveryAddress.city} onChange={e => setDeliveryAddress(current => ({ ...current, city: e.target.value }))} />
                  <input aria-label="Region" className="input-field" placeholder="Region / state" value={deliveryAddress.region} onChange={e => setDeliveryAddress(current => ({ ...current, region: e.target.value }))} />
                  <input aria-label="Postal code" className="input-field" placeholder="Postal code" value={deliveryAddress.postalCode} onChange={e => setDeliveryAddress(current => ({ ...current, postalCode: e.target.value }))} />
                  <input aria-label="Country" className="input-field" placeholder="Country" value={deliveryAddress.country} onChange={e => setDeliveryAddress(current => ({ ...current, country: e.target.value }))} />
                </div>
                <input aria-label="Delivery notes" className="input-field w-full" placeholder="Delivery notes (optional)" value={deliveryAddress.notes} onChange={e => setDeliveryAddress(current => ({ ...current, notes: e.target.value }))} />
              </fieldset>
            )}
            </section>

            <section className="space-y-3">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                  <h3 className="text-base font-semibold text-[#173c32]">Order items</h3>
                  <p className="mt-1 text-sm text-[#52645c]">Add each dish and quantity; notes stay with the kitchen ticket.</p>
                </div>
                <button type="button" onClick={addLine} className="inline-flex items-center gap-1 rounded-md border border-[#b8c5b8] bg-white px-3 py-2 text-sm font-medium text-[#17483a] hover:bg-[#e9ede5]"><Plus size={15} /> Add item</button>
              </div>
              <div className="space-y-3">
                {orderLines.map((line, idx) => (
                  <div key={line.id} className="grid gap-2 rounded-md border border-[#d8ded5] bg-white p-3 sm:grid-cols-[minmax(0,1fr)_8rem_auto]">
                    <label className="block min-w-0 text-sm font-medium text-[#354b40]">
                      Item {idx + 1}
                      <select aria-label={`Item ${idx + 1}`} value={line.menuItemId} onChange={e => updateLine(line.id, 'menuItemId', e.target.value)} className="input-field mt-1 w-full">
                      <option value="">Select item...</option>
                      {allMenuItems.filter(m => m.isAvailable).map(m => <option key={m.id} value={m.id}>{m.name} — {formatMoney(m.price)}</option>)}
                      </select>
                    </label>
                    <label className="block text-sm font-medium text-[#354b40]">
                      Quantity
                      <div className="mt-1 flex items-center gap-1">
                        <button type="button" aria-label={`Decrease item ${idx + 1} quantity`} onClick={() => updateLine(line.id, 'quantity', Math.max(1, line.quantity - 1))} className="rounded-md p-2 text-[#40564a] hover:bg-[#e9ede5]"><Minus size={14} /></button>
                        <input aria-label={`Item ${idx + 1} quantity`} type="number" min={1} value={line.quantity} onChange={e => updateLine(line.id, 'quantity', Number.parseInt(e.target.value, 10) || 1)} className="input-field w-16 text-center tabular-nums" />
                        <button type="button" aria-label={`Increase item ${idx + 1} quantity`} onClick={() => updateLine(line.id, 'quantity', line.quantity + 1)} className="rounded-md p-2 text-[#40564a] hover:bg-[#e9ede5]"><Plus size={14} /></button>
                      </div>
                    </label>
                    <div className="flex justify-end sm:pt-6">
                      {orderLines.length > 1 && (
                        <button type="button" aria-label={`Remove item ${idx + 1}`} onClick={() => removeLine(line.id)} className="rounded-md p-2 text-[#9b3b2b] hover:bg-[#fff1ec]"><X size={15} /></button>
                      )}
                    </div>
                    <label className="block text-sm font-medium text-[#354b40] sm:col-span-3">
                      Kitchen note <span className="font-normal text-[#52645c]">(optional)</span>
                      <input value={line.notes} onChange={event => updateLine(line.id, 'notes', event.target.value)} className="input-field mt-1" maxLength={240} placeholder="No onions, sauce on the side…" />
                    </label>
                  </div>
                ))}
              </div>
              <div className="flex justify-end border-t border-[#d8ded5] pt-3 text-sm">
                <p className="text-[#52645c]">Items subtotal <span className="ml-3 font-semibold tabular-nums text-[#173c32]">{formatMoney(draftSubtotal)}</span></p>
              </div>
            </section>

            <section className="space-y-4 border-t border-[#d8ded5] pt-5">
              <div>
                <h3 className="text-base font-semibold text-[#173c32]">Price adjustments</h3>
                <p className="mt-1 text-sm text-[#52645c]">Set the tip and one promotion, discount, or comp before saving.</p>
              </div>
              <label className="block max-w-xs text-sm font-medium text-[#354b40]">
                Tip amount
                <input type="number" min={0} step="0.01" value={tipAmount} onChange={event => setTipAmount(event.target.value)} className="input-field mt-1" placeholder="0.00" />
              </label>
              <div className="flex flex-wrap gap-2" role="group" aria-label="Order adjustment type">
                {[
                  { value: 'promotion', label: 'Promotion' },
                  { value: 'discount', label: 'Manual discount' },
                  { value: 'comp', label: 'Comp order' },
                ].map(option => (
                  <button
                    key={option.value}
                    type="button"
                    aria-pressed={adjustmentType === option.value}
                    onClick={() => setAdjustmentType(current => current === option.value ? null : option.value as typeof current)}
                    className={`rounded-md border px-3 py-2 text-sm font-medium ${adjustmentType === option.value ? 'border-[#173c32] bg-[#173c32] text-[#fffdf5]' : 'border-[#c9d2c8] bg-white text-[#173c32] hover:bg-[#e9ede5]'}`}
                  >
                    {option.label}
                  </button>
                ))}
              </div>
              {adjustmentType === 'promotion' && (
                <div className="grid gap-3 sm:grid-cols-[minmax(0,1fr)_auto]">
                  <label className="block text-sm font-medium text-[#354b40]">
                    Promotion code
                    <input aria-label="Promotion code" className="input-field mt-1" value={promotionCode} onChange={event => setPromotionCode(event.target.value)} placeholder="Enter code" />
                  </label>
                  <p className="self-end pb-2 text-sm text-[#52645c]">A promotion cannot be combined with a manual discount or comp.</p>
                </div>
              )}
              {adjustmentType === 'discount' && (
                <div className="grid gap-3 sm:grid-cols-2">
                  <label className="block text-sm font-medium text-[#354b40]">
                    Discount amount
                    <input type="number" min={0} step="0.01" className="input-field mt-1" placeholder="0.00" value={discountAmount} onChange={event => setDiscountAmount(event.target.value)} />
                  </label>
                  <label className="block text-sm font-medium text-[#354b40]">
                    Reason
                    <input className="input-field mt-1" placeholder="Reason for adjustment" value={discountReason} onChange={event => setDiscountReason(event.target.value)} />
                  </label>
                </div>
              )}
              {adjustmentType === 'comp' && (
                <div className="grid gap-3 sm:grid-cols-2">
                  <label className="block text-sm font-medium text-[#354b40]">
                    Comped by
                    <select className="input-field mt-1" value={compStaffId} onChange={event => setCompStaffId(event.target.value)} disabled={staffMembersLoading || !!staffMembersError}>
                      <option value="">Select staff member…</option>
                      {(staffMembers ?? []).map(staff => <option key={staff.id} value={staff.id}>{staff.firstName} {staff.lastName}</option>)}
                    </select>
                  </label>
                  <label className="block text-sm font-medium text-[#354b40]">
                    Comp reason
                    <input className="input-field mt-1" placeholder="Reason for comp" value={compReason} onChange={event => setCompReason(event.target.value)} />
                  </label>
                  {staffMembersLoading && <p role="status" className="text-sm text-[#52645c]">Loading staff…</p>}
                  {staffMembersError && <div role="alert" className="flex items-center gap-3 text-sm text-[#8b3022]">Could not load staff: {staffMembersError}<button type="button" className="btn-secondary text-xs" onClick={refreshStaffMembers}>Retry</button></div>}
                  <p className="text-sm text-[#52645c] sm:col-span-2">Manager or owner authorization is checked when the comp is applied.</p>
                </div>
              )}
            </section>

            <OrderSplitPlanBuilder
              lines={orderLines
                .filter(line => line.menuItemId && line.quantity > 0)
                .map(line => ({
                  id: line.id,
                  itemName: allMenuItems.find(item => item.id === line.menuItemId)?.name ?? 'Menu item',
                  quantity: line.quantity,
                }))}
              plan={splitPlan}
              onChange={setSplitPlan}
            />

            <div className="flex flex-wrap items-center justify-between gap-3 border-t border-[#d8ded5] pt-4">
              <p className="text-sm text-[#52645c]">Payment method and contact details are added after the order is saved.</p>
              <div className="flex gap-3">
                <button type="button" onClick={closeNewOrder} disabled={actionLoading} className="btn-secondary">Cancel</button>
              <button
                type="button"
                onClick={() => void handlePlaceOrder()}
                disabled={actionLoading || (fulfillmentType === 'Delivery' && !deliveryAddress.street.trim())}
                className="rounded-md bg-[#173c32] px-4 py-2.5 font-semibold text-[#fffdf5] transition-colors hover:bg-[#245947] disabled:cursor-not-allowed disabled:opacity-60"
              >
                {actionLoading ? 'Saving order…' : 'Save order & continue'}
              </button>
              </div>
            </div>
          </div>
          )}
        </Modal>
      )}
    </div>
  );
}
