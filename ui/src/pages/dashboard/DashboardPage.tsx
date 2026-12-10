import { useState } from 'react';
import { ArrowRight, Building2, ChefHat, CircleAlert, CircleCheck, Clock3, Package, Store } from 'lucide-react';
import { BarChart, Bar, ComposedChart, Legend, Line, XAxis, YAxis, CartesianGrid, Tooltip, ResponsiveContainer, PieChart, Pie, Cell } from 'recharts';
import { useNavigate } from 'react-router-dom';
import { reportsApi, ordersApi, kitchenApi, storefrontAdminApi, venuesApi } from '../../lib/services';
import { useApi } from '../../hooks/useApi';
import { LoadingSpinner, ErrorBanner, VenueSelector } from '../../components/shared';
import { useAuth } from '../../hooks/useAuth';
import { useEntitlements } from '../../hooks/useEntitlements';
import { useMyPermissions } from '../../hooks/useMyPermissions';
import { RoleDashboard } from './RoleDashboard';
import './overview.css';

interface WorkspaceLink {
  title: string;
  to: string;
  description: string;
  moduleKey: string;
  controllers: string[];
}

const jobWorkspaces: Record<string, WorkspaceLink[]> = {
  GeneralStaff: [
    { title: 'Open orders', to: '/orders', description: 'Take and progress customer orders.', moduleKey: 'pos_orders', controllers: ['Orders'] },
    { title: 'Time clock', to: '/time-clock', description: 'Clock in, manage breaks, and review your time.', moduleKey: 'time_scheduling_attendance', controllers: ['TimeClock'] },
  ],
  FrontDesk: [
    { title: 'Hotel front desk', to: '/hotel', description: 'Manage arrivals, deposits, check-ins, and guest folios.', moduleKey: 'hotel_pms', controllers: ['HotelPms'] },
    { title: 'Room readiness', to: '/hotel', description: 'Review room availability and guest arrivals.', moduleKey: 'hotel_pms', controllers: ['HotelPms'] },
  ],
  Housekeeping: [
    { title: 'Housekeeping queue', to: '/hotel', description: 'Work room-cleaning tasks and update room status.', moduleKey: 'hotel_pms', controllers: ['HotelPms'] },
  ],
  Finance: [
    { title: 'Finance operations', to: '/finance', description: 'Post journals, settle invoices, and reconcile bank activity.', moduleKey: 'finance_accounting', controllers: ['Finance'] },
    { title: 'Hotel folios', to: '/hotel', description: 'Review folio balances, settlements, and night audits.', moduleKey: 'hotel_pms', controllers: ['HotelPms'] },
  ],
  PayrollHr: [
    { title: 'Payroll operations', to: '/payroll', description: 'Process payroll, payslips, filings, and payment journals.', moduleKey: 'payroll_compliance', controllers: ['Payroll'] },
    { title: 'Staff records', to: '/staff', description: 'Maintain employee and compensation records.', moduleKey: 'staff_hr_access', controllers: ['StaffMembers'] },
  ],
  RestaurantOperations: [
    { title: 'Orders', to: '/orders', description: 'Manage open service orders.', moduleKey: 'pos_orders', controllers: ['Orders'] },
    { title: 'Dining floor', to: '/tables', description: 'Manage tables, reservations, and waitlist activity.', moduleKey: 'tables_reservations', controllers: ['DiningTables', 'DiningSections'] },
  ],
  KitchenManager: [
    { title: 'Kitchen display', to: '/kitchen', description: 'Manage kitchen tickets and station setup.', moduleKey: 'kitchen_kds', controllers: ['Kitchen'] },
  ],
  KitchenStaff: [
    { title: 'Kitchen ticket queue', to: '/kitchen', description: 'Start, complete, and bump kitchen tickets.', moduleKey: 'kitchen_kds', controllers: ['Kitchen'] },
  ],
  InventoryPurchasing: [
    { title: 'Inventory', to: '/inventory', description: 'Manage stock levels, counts, and adjustments.', moduleKey: 'inventory_stock', controllers: ['Inventory', 'InventoryCounts'] },
    { title: 'Purchasing', to: '/suppliers', description: 'Manage suppliers and purchasing workflows.', moduleKey: 'procurement_suppliers', controllers: ['Suppliers'] },
  ],
  Server: [
    { title: 'Service orders', to: '/orders', description: 'Take orders and progress service.', moduleKey: 'pos_orders', controllers: ['Orders'] },
    { title: 'Dining floor', to: '/tables', description: 'Review table assignments and service sections.', moduleKey: 'tables_reservations', controllers: ['DiningTables', 'DiningSections'] },
  ],
  Host: [
    { title: 'Reservations', to: '/reservations', description: 'Confirm and seat upcoming reservations.', moduleKey: 'tables_reservations', controllers: ['Reservations'] },
    { title: 'Waitlist', to: '/waitlist', description: 'Manage guest wait times and seating.', moduleKey: 'tables_reservations', controllers: ['Waitlist'] },
  ],
  Bartender: [
    { title: 'Bar orders', to: '/orders', description: 'Prepare and progress bar orders.', moduleKey: 'pos_orders', controllers: ['Orders'] },
  ],
  Cashier: [
    { title: 'Payments', to: '/payments', description: 'Take and reconcile customer payments.', moduleKey: 'pos_orders', controllers: ['Payments'] },
  ],
};

const availableWorkspaces: WorkspaceLink[] = [
  { title: 'Venues', to: '/venues', description: 'View venues available to your account.', moduleKey: '', controllers: ['Venues'] },
  { title: 'Orders', to: '/orders', description: 'View and process service orders.', moduleKey: 'pos_orders', controllers: ['Orders'] },
  { title: 'Kitchen display', to: '/kitchen', description: 'View and progress kitchen tickets.', moduleKey: 'kitchen_kds', controllers: ['Kitchen'] },
  { title: 'Dining tables', to: '/tables', description: 'View table availability and floor sections.', moduleKey: 'tables_reservations', controllers: ['DiningTables', 'DiningSections'] },
  { title: 'Reservations', to: '/reservations', description: 'View and manage guest reservations.', moduleKey: 'tables_reservations', controllers: ['Reservations'] },
  { title: 'Waitlist', to: '/waitlist', description: 'View and manage the guest waitlist.', moduleKey: 'tables_reservations', controllers: ['Waitlist'] },
  { title: 'Payments', to: '/payments', description: 'View and process customer payments.', moduleKey: 'pos_orders', controllers: ['Payments'] },
  { title: 'Hotel operations', to: '/hotel', description: 'Open the hotel guest and rooms workspace.', moduleKey: 'hotel_pms', controllers: ['HotelPms'] },
  { title: 'Inventory', to: '/inventory', description: 'Review stock, counts and adjustments.', moduleKey: 'inventory_stock', controllers: ['Inventory', 'InventoryCounts'] },
  { title: 'Inventory categories', to: '/inventory/categories', description: 'Review the inventory categories available to your account.', moduleKey: 'inventory_stock', controllers: ['InventoryCategories'] },
  { title: 'Menu and recipes', to: '/menu', description: 'Review menu items and recipe ingredients.', moduleKey: 'menu_catalog', controllers: ['MenuItems'] },
  { title: 'Menu categories', to: '/menu/categories', description: 'Review menu categories available to your account.', moduleKey: 'menu_catalog', controllers: ['MenuCategories'] },
  { title: 'Scheduling', to: '/scheduling/shifts', description: 'Review shift assignments and schedules.', moduleKey: 'time_scheduling_attendance', controllers: ['ShiftAssignments'] },
  { title: 'Time clock', to: '/time-clock', description: 'Clock in and review work time.', moduleKey: 'time_scheduling_attendance', controllers: ['TimeClock'] },
  { title: 'Time off', to: '/time-off', description: 'Review and manage time-off requests.', moduleKey: 'time_scheduling_attendance', controllers: ['TimeOff'] },
  { title: 'Finance', to: '/finance', description: 'Review accounting and finance operations.', moduleKey: 'finance_accounting', controllers: ['Finance'] },
  { title: 'Payroll', to: '/payroll', description: 'Review payroll operations and payslips.', moduleKey: 'payroll_compliance', controllers: ['Payroll'] },
  { title: 'Staff records', to: '/staff', description: 'Open staff and HR records.', moduleKey: 'staff_hr_access', controllers: ['StaffMembers'] },
  { title: 'Purchasing', to: '/suppliers', description: 'Review suppliers and purchase orders.', moduleKey: 'procurement_suppliers', controllers: ['Suppliers'] },
  { title: 'Deliveries', to: '/deliveries', description: 'Review delivery assignments and fulfillment.', moduleKey: 'delivery_fulfillment', controllers: ['Deliveries'] },
  { title: 'Customers', to: '/customers', description: 'Review customer profiles and activity.', moduleKey: 'crm_loyalty_giftcards', controllers: ['Customers'] },
  { title: 'Loyalty', to: '/loyalty', description: 'Review loyalty membership and transactions.', moduleKey: 'crm_loyalty_giftcards', controllers: ['Loyalty'] },
  { title: 'Gift cards', to: '/gift-cards', description: 'Review gift card balances and activity.', moduleKey: 'crm_loyalty_giftcards', controllers: ['GiftCards'] },
  { title: 'Promotions', to: '/promotions', description: 'Review and manage active promotions.', moduleKey: 'crm_loyalty_giftcards', controllers: ['Promotions'] },
  { title: 'Reports', to: '/reports', description: 'Open reports available to your account.', moduleKey: 'reporting_analytics', controllers: ['Reporting'] },
  { title: 'Audit history', to: '/audit-log', description: 'Review authorized operational audit records.', moduleKey: 'audit_compliance_logs', controllers: ['AuditLogs'] },
  { title: 'Meal booking', to: '/meal-booking', description: 'Review meal plans, schedules and order activity.', moduleKey: 'corporate_meal_portal', controllers: ['MealBooking', 'MealPortal'] },
  { title: 'Tax rates', to: '/tax-rates', description: 'Review configured tax rates.', moduleKey: 'finance_accounting', controllers: ['TaxRates'] },
  { title: 'Storefront registrations', to: '/storefront/registrations', description: 'Review storefront registrations and submitted files.', moduleKey: 'storefront_online_ordering', controllers: ['StorefrontRegistrationFiles', 'StorefrontAdmin'] },
  { title: 'Storefront dashboard', to: '/storefront', description: 'Review customer signups, subscriber growth, and storefront account status.', moduleKey: 'storefront_online_ordering', controllers: ['StorefrontAdmin'] },
  { title: 'Storefront operations', to: '/storefront/operations', description: 'Review online orders and storefront activity.', moduleKey: 'storefront_online_ordering', controllers: ['StorefrontAdmin', 'StorefrontOrders'] },
  { title: 'Storefront settings', to: '/storefront/settings', description: 'Review storefront configuration.', moduleKey: 'storefront_online_ordering', controllers: ['StorefrontSettings'] },
  { title: 'Integrations', to: '/settings/integrations', description: 'Open connected integrations and webhook tools.', moduleKey: 'integrations_api_webhooks', controllers: ['WebhookSubscriptions'] },
  { title: 'Billing', to: '/settings/billing', description: 'Review subscription and billing details.', moduleKey: '', controllers: ['TenantSubscription'] },
  { title: 'Notifications', to: '/settings/notifications', description: 'Review notification preferences.', moduleKey: '', controllers: ['Notifications'] },
];

function getDateRange(days: number) {
  const to = new Date();
  const from = new Date(to);
  from.setUTCDate(from.getUTCDate() - (days - 1));
  return { from: from.toISOString().slice(0, 10), to: to.toISOString().slice(0, 10) };
}

export function DashboardPage() {
  const { user } = useAuth();
  const { loading: entitlementsLoading, hasModule } = useEntitlements();
  const { loading: permissionsLoading, error: permissionsError, canAccessController } = useMyPermissions();
  const isJobRoleUser = user?.role !== 'Owner';
  const [venueId, setVenueId] = useState('');
  const [rangeDays, setRangeDays] = useState(7);
  const navigate = useNavigate();
  const dates = getDateRange(rangeDays);
  const showModuleLink = (moduleKey: string) => !entitlementsLoading && hasModule(moduleKey);
  const canSeeStorefront = !entitlementsLoading && !permissionsLoading
    && hasModule('storefront_online_ordering') && canAccessController('StorefrontAdmin');

  const { data: storefrontAccounts, loading: storefrontLoading, error: storefrontError } = useApi(
    () => storefrontAdminApi.accounts(),
    [],
    !isJobRoleUser && canSeeStorefront,
  );

  const { data: salesSummary, loading: salesLoading, error: salesError, refresh } = useApi(
    () => reportsApi.salesSummary(venueId, dates.from, dates.to),
    [venueId, dates.from, dates.to],
    !!venueId && !isJobRoleUser
  );

  const { data: salesByItem, loading: itemsLoading, error: itemsError, refresh: refreshItems } = useApi(
    () => reportsApi.salesByItem(venueId, dates.from, dates.to),
    [venueId, dates.from, dates.to],
    !!venueId && !isJobRoleUser
  );

  const { data: salesTrend, loading: trendLoading, error: trendError, refresh: refreshTrend } = useApi(
    () => reportsApi.salesTrend(venueId, dates.from, dates.to),
    [venueId, dates.from, dates.to],
    !!venueId && !isJobRoleUser
  );

  const { data: selectedVenue, loading: venueLoading, error: venueError, refresh: refreshVenue } = useApi(
    () => venueId ? venuesApi.get(venueId) : Promise.resolve(null),
    [venueId],
    !!venueId && !isJobRoleUser
  );

  const { data: recentOrders, loading: ordersLoading, error: ordersError, refresh: refreshOrders } = useApi(
    () => ordersApi.list(venueId),
    [venueId],
    !!venueId && !isJobRoleUser
  );

  const { data: lowStock, loading: stockLoading, error: stockError, refresh: refreshStock } = useApi(
    () => reportsApi.lowStock(venueId),
    [venueId],
    !!venueId && !isJobRoleUser
  );

  const { data: tickets, loading: ticketsLoading, error: ticketsError, refresh: refreshTickets } = useApi(
    () => kitchenApi.listTickets({ venueId: venueId || undefined, activeOnly: true }),
    [venueId],
    !!venueId && !isJobRoleUser
  );

  if (isJobRoleUser) {
    if (permissionsLoading || entitlementsLoading) return <LoadingSpinner message="Preparing your workspace..." />;
    if (permissionsError) return <ErrorBanner error={permissionsError} onRetry={() => window.location.reload()} />;
    const assignedWorkspaces = user?.jobRoles.flatMap(role => jobWorkspaces[role] ?? []) ?? [];
    const workspaceLinks = [...new Map(
      [...assignedWorkspaces, ...availableWorkspaces]
        .filter(item => showModuleLink(item.moduleKey) && canAccessController(item.controllers))
        .map(item => [item.to + item.title, item]),
    ).values()];
    return <RoleDashboard workspaceLinks={workspaceLinks} />;
  }

  const loading = salesLoading || itemsLoading || ordersLoading || stockLoading || ticketsLoading || venueLoading;
  const venueSelector = (
    <label className="venue-board__venue-control">
      <span>Venue</span>
      <VenueSelector value={venueId} onChange={setVenueId} className="venue-board__select" />
    </label>
  );
  const header = (
    <header className="venue-board__header">
      <div>
        <h2>Service overview</h2>
        <p>Trading and service exceptions for the selected venue.</p>
      </div>
      {venueSelector}
    </header>
  );
  if (!venueId) {
    return (
      <div className="venue-board">
        {header}
        <section className="venue-board__empty">
          <Building2 size={24} aria-hidden="true" />
          <h3>Choose a venue to see operations</h3>
          <p>Once a venue is available, its trading summary, service queue, and stock alerts will appear here.</p>
        </section>
      </div>
    );
  }
  if (loading) {
    return <div className="venue-board">{header}<div className="venue-board__state" role="status"><LoadingSpinner message="Loading venue overview..." /></div></div>;
  }
  if (venueError) {
    return <div className="venue-board">{header}<ErrorBanner error={venueError} onRetry={refreshVenue} /></div>;
  }
  if (!selectedVenue?.currencyCode) {
    return <div className="venue-board">{header}<ErrorBanner error="Configure a supported currency for the selected venue before viewing financial totals." /></div>;
  }
  if (salesError) {
    return <div className="venue-board">{header}<ErrorBanner error={salesError} onRetry={refresh} /></div>;
  }

  const currencyCode = selectedVenue.currencyCode;
  const formatMoney = (amount: number) =>
    new Intl.NumberFormat(undefined, { style: 'currency', currency: currencyCode }).format(amount);
  const activeTickets = (tickets ?? []).filter(t => t.status !== 'Bumped' && t.status !== 'Voided');
  const lateTickets = activeTickets.filter(t => t.ageSeverity === 'Late').length;
  const orders = [...(recentOrders ?? [])]
    .sort((a, b) => Date.parse(b.placedAt) - Date.parse(a.placedAt))
    .slice(0, 6);
  const stockItems = lowStock?.items ?? [];

  const pieColors: Record<string, string> = {
    DineIn: '#2d9a8d',
    Pickup: '#e6b642',
    Delivery: '#52708b',
  };
  const pieData = (salesTrend?.fulfillmentMix ?? []).map(item => ({
    name: item.fulfillmentType === 'DineIn' ? 'Dine-in' : item.fulfillmentType,
    value: item.orderCount,
    color: pieColors[item.fulfillmentType] ?? '#82919d',
  }));
  const hasTrendSales = salesTrend?.dailySales.some(point => point.orderCount > 0) ?? false;

  // Top 5 items for bar chart
  const topItems = (salesByItem ?? []).slice(0, 5);

  return (
    <div className="venue-board">
      {header}

      <section className="venue-board__trading">
        <div className="venue-board__trading-heading">
          <div>
            <h2>Trading overview</h2>
            <p>{selectedVenue.name} <span aria-hidden="true">·</span> Last {rangeDays} days · UTC</p>
          </div>
          <div className="venue-board__trading-actions">
            <label>
              <span>Period</span>
              <select aria-label="Trading period" value={rangeDays} onChange={event => setRangeDays(Number(event.target.value))}>
                <option value={7}>7 days</option>
                <option value={30}>30 days</option>
                <option value={90}>90 days</option>
              </select>
            </label>
            {showModuleLink('pos_orders') && (
              <button type="button" onClick={() => navigate('/orders')} className="venue-board__action venue-board__action--light">
                New order <ArrowRight size={15} aria-hidden="true" />
              </button>
            )}
          </div>
        </div>
        <div className="venue-board__readouts">
          <div className="venue-board__revenue">
            <span>Revenue</span>
            <strong>{formatMoney(salesSummary?.revenue ?? 0)}</strong>
          </div>
          <dl className="venue-board__metrics">
            <div>
              <dt>Orders</dt>
              <dd>{salesSummary?.orderCount ?? 0}</dd>
            </div>
            <div>
              <dt>Average order</dt>
              <dd>{formatMoney(salesSummary?.averageOrderValue ?? 0)}</dd>
            </div>
            <div>
              <dt>Kitchen active</dt>
              <dd>{ticketsError ? '—' : activeTickets.length}</dd>
              <small>{ticketsError ? 'Status unavailable' : `${lateTickets} late`}</small>
            </div>
          </dl>
        </div>
      </section>

      {canSeeStorefront && (
        <section className="venue-board__storefront">
          <Store size={20} aria-hidden="true" />
          <div className="venue-board__storefront-copy">
            <h3>Storefront subscribers</h3>
            <p>
              {storefrontLoading ? 'Loading customer account activity…' : storefrontError
                ? 'Subscriber activity could not be loaded.'
                : `${storefrontAccounts?.length ?? 0} customer accounts · ${(storefrontAccounts ?? []).filter(account => account.status === 'PendingApproval').length} awaiting review`}
            </p>
            {storefrontError && <p className="venue-board__inline-error">{storefrontError}</p>}
          </div>
          <button type="button" onClick={() => navigate('/storefront')} className="venue-board__action">
            Open storefront <ArrowRight size={15} aria-hidden="true" />
          </button>
        </section>
      )}

      <div className="venue-board__work-grid">
        <section className="venue-board__panel">
          <div className="venue-board__panel-heading">
            <div>
              <h2>Needs attention</h2>
              <p>Service and stock exceptions</p>
            </div>
            <CircleAlert size={19} aria-hidden="true" />
          </div>
          <div className="venue-board__attention-list">
            {ticketsError ? (
              <div className="venue-board__attention-row venue-board__attention-row--error">
                <CircleAlert size={18} aria-hidden="true" />
                <div className="venue-board__attention-copy">
                  <strong>Kitchen status unavailable</strong>
                  <span>{ticketsError}</span>
                  <button type="button" onClick={() => void refreshTickets()}>Retry kitchen status</button>
                </div>
              </div>
            ) : lateTickets > 0 ? (
              <div className="venue-board__attention-row venue-board__attention-row--urgent">
                <Clock3 size={18} aria-hidden="true" />
                <div className="venue-board__attention-copy">
                  <strong>{lateTickets} kitchen ticket{lateTickets === 1 ? '' : 's'} running late</strong>
                  <span>Review the active kitchen queue.</span>
                </div>
                {showModuleLink('kitchen_kds') && <button type="button" onClick={() => navigate('/kitchen')}>Open kitchen</button>}
              </div>
            ) : !ticketsError && (
              <div className="venue-board__attention-row">
                <ChefHat size={18} aria-hidden="true" />
                <div className="venue-board__attention-copy">
                  <strong>Kitchen tickets</strong>
                  <span>{activeTickets.length} active · no late tickets</span>
                </div>
              </div>
            )}

            {stockError ? (
              <div className="venue-board__attention-row venue-board__attention-row--error">
                <CircleAlert size={18} aria-hidden="true" />
                <div className="venue-board__attention-copy">
                  <strong>Stock status unavailable</strong>
                  <span>{stockError}</span>
                  <button type="button" onClick={() => void refreshStock()}>Retry stock status</button>
                </div>
              </div>
            ) : stockItems.length > 0 ? (
              stockItems.slice(0, 3).map(item => (
                <div key={item.name} className="venue-board__attention-row venue-board__attention-row--watch">
                  <Package size={18} aria-hidden="true" />
                  <div className="venue-board__attention-copy">
                    <strong>{item.name}</strong>
                    <span>{item.currentQuantity} {item.unit} remaining · reorder needed</span>
                  </div>
                  {showModuleLink('inventory_stock') && <button type="button" onClick={() => navigate('/inventory')}>Review stock</button>}
                </div>
              ))
            ) : !stockError && (
              <div className="venue-board__attention-row">
                <CircleCheck size={18} aria-hidden="true" />
                <div className="venue-board__attention-copy">
                  <strong>Stock check</strong>
                  <span>No low-stock items in this snapshot.</span>
                </div>
              </div>
            )}
          </div>
        </section>

        <section className="venue-board__panel venue-board__orders">
          <div className="venue-board__panel-heading">
            <div>
              <h2>Recent orders</h2>
              <p>Latest activity at this venue</p>
            </div>
            {showModuleLink('pos_orders') && (
              <button type="button" onClick={() => navigate('/orders')} className="venue-board__text-action">
                View orders <ArrowRight size={15} aria-hidden="true" />
              </button>
            )}
          </div>
          {ordersError ? (
            <div className="venue-board__data-state" role="alert">
              <p>Orders could not be loaded: {ordersError}</p>
              <button type="button" onClick={() => void refreshOrders()}>Retry orders</button>
            </div>
          ) : orders.length === 0 ? (
            <div className="venue-board__data-state">No orders have been placed at this venue yet.</div>
          ) : (
            <div className="venue-board__table-scroll">
              <table className="venue-board__table">
                <thead>
                  <tr><th>Order</th><th>Type</th><th>Status</th><th>Placed</th><th className="venue-board__amount">Total</th></tr>
                </thead>
                <tbody>
                  {orders.map(order => (
                    <tr key={order.id}>
                      <td><strong>#{order.orderNumber}</strong></td>
                      <td>{order.fulfillmentType === 'DineIn' ? 'Dine-in' : order.fulfillmentType}</td>
                      <td><span className={`venue-board__status venue-board__status--${orderStatusTone(order.status)}`}>{orderStatusLabel(order.status)}</span></td>
                      <td>{new Date(order.placedAt).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}</td>
                      <td className="venue-board__amount">{formatMoney(order.total)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>
      </div>

      <div className="venue-board__charts">
        <section className="venue-board__panel venue-board__chart--wide">
          <div className="venue-board__panel-heading">
            <div>
              <h2>Sales and order trend</h2>
              <p>Completed, non-refunded orders · daily UTC totals</p>
            </div>
          </div>
          {trendError ? (
            <div className="venue-board__data-state" role="alert">
              <p>Sales trend could not be loaded: {trendError}</p>
              <button type="button" onClick={() => void refreshTrend()}>Retry sales trend</button>
            </div>
          ) : trendLoading ? (
            <div className="venue-board__chart-empty" role="status">Loading daily sales trend…</div>
          ) : !hasTrendSales ? (
            <div className="venue-board__chart-empty">No completed sales in this period.</div>
          ) : (
            <ResponsiveContainer width="100%" height={280}>
              <ComposedChart data={salesTrend?.dailySales ?? []} margin={{ top: 8, right: 12, left: 8, bottom: 8 }}>
                <CartesianGrid vertical={false} stroke="#dce4e5" />
                <XAxis dataKey="date" stroke="#71808b" tick={{ fill: '#526575' }} fontSize={11} minTickGap={22} tickFormatter={value => String(value).slice(5)} />
                <YAxis yAxisId="revenue" stroke="#71808b" tick={{ fill: '#526575' }} fontSize={11} tickFormatter={value => formatMoney(Number(value))} width={78} />
                <YAxis yAxisId="orders" orientation="right" stroke="#71808b" tick={{ fill: '#526575' }} fontSize={11} allowDecimals={false} width={42} />
                <Tooltip
                  contentStyle={{ backgroundColor: 'var(--surface)', borderColor: 'var(--border)', color: 'var(--text-primary)', borderRadius: '8px' }}
                  labelStyle={{ color: 'var(--text-primary)' }}
                  formatter={(value, name) => [String(name).toLowerCase().includes('revenue') && typeof value === 'number' ? formatMoney(value) : value ?? '', String(name).toLowerCase().includes('revenue') ? 'Revenue' : 'Orders']}
                />
                <Legend />
                <Line yAxisId="revenue" type="monotone" dataKey="revenue" name="Revenue" stroke="#2d9a8d" strokeWidth={2.5} dot={false} />
                <Line yAxisId="orders" type="monotone" dataKey="orderCount" name="Orders" stroke="#52708b" strokeWidth={2} dot={false} />
              </ComposedChart>
            </ResponsiveContainer>
          )}
        </section>

        <section className="venue-board__panel">
          <div className="venue-board__panel-heading">
            <div>
              <h2>Top selling items</h2>
              <p>Revenue · selected period</p>
            </div>
          </div>
          {itemsError ? (
            <div className="venue-board__data-state" role="alert">
              <p>Product sales could not be loaded: {itemsError}</p>
              <button type="button" onClick={() => void refreshItems()}>Retry product sales</button>
            </div>
          ) : topItems.length === 0 ? (
            <div className="venue-board__chart-empty">No product sales in this period.</div>
          ) : (
            <ResponsiveContainer width="100%" height={260}>
              <BarChart data={topItems} margin={{ top: 8, right: 12, left: 8, bottom: 8 }}>
                <CartesianGrid vertical={false} stroke="#dce4e5" />
                <XAxis dataKey="menuItemName" stroke="#71808b" tick={{ fill: '#526575' }} fontSize={11} interval={0} angle={-12} textAnchor="end" height={54} />
                <YAxis stroke="#71808b" tick={{ fill: '#526575' }} fontSize={11} tickFormatter={value => formatMoney(Number(value))} width={78} />
                <Tooltip
                  contentStyle={{ backgroundColor: 'var(--surface)', borderColor: 'var(--border)', color: 'var(--text-primary)', borderRadius: '8px' }}
                  labelStyle={{ color: 'var(--text-primary)' }}
                  formatter={value => [typeof value === 'number' ? formatMoney(value) : String(value ?? ''), 'Revenue']}
                />
                <Bar dataKey="revenue" fill="#2d9a8d" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          )}
        </section>

        <section className="venue-board__panel">
          <div className="venue-board__panel-heading">
            <div>
              <h2>Order mix</h2>
              <p>Fulfilment type · completed, non-refunded orders</p>
            </div>
          </div>
          {trendError ? (
            <div className="venue-board__data-state" role="alert">
              <p>Order mix is unavailable because the sales trend could not be loaded.</p>
              <button type="button" onClick={() => void refreshTrend()}>Retry order mix</button>
            </div>
          ) : trendLoading ? (
            <div className="venue-board__chart-empty" role="status">Loading order mix…</div>
          ) : pieData.length === 0 ? (
            <div className="venue-board__chart-empty">Order mix appears after completed sales.</div>
          ) : (
            <>
              <ResponsiveContainer width="100%" height={220}>
                <PieChart>
                  <Pie data={pieData} cx="50%" cy="50%" innerRadius={58} outerRadius={86} dataKey="value" paddingAngle={3}>
                    {pieData.map(entry => <Cell key={entry.name} fill={entry.color} />)}
                  </Pie>
                  <Tooltip
                    contentStyle={{ backgroundColor: 'var(--surface)', borderColor: 'var(--border)', color: 'var(--text-primary)', borderRadius: '8px' }}
                    labelStyle={{ color: 'var(--text-primary)' }}
                    formatter={(value, _name, item) => [value ?? '', item.payload.name]}
                  />
                </PieChart>
              </ResponsiveContainer>
              <div className="venue-board__legend">
                {pieData.map(item => (
                  <div key={item.name}><span style={{ backgroundColor: item.color }} />{item.name}<strong>{item.value}</strong></div>
                ))}
              </div>
            </>
          )}
        </section>
      </div>

      <nav className="venue-board__shortcuts" aria-label="Dashboard shortcuts">
        <span>Open workspace</span>
        {showModuleLink('kitchen_kds') && <button type="button" onClick={() => navigate('/kitchen')}>Kitchen <ArrowRight size={14} aria-hidden="true" /></button>}
        {showModuleLink('inventory_stock') && <button type="button" onClick={() => navigate('/inventory')}>Inventory <ArrowRight size={14} aria-hidden="true" /></button>}
        {showModuleLink('staff_hr_access') && <button type="button" onClick={() => navigate('/staff')}>Staff <ArrowRight size={14} aria-hidden="true" /></button>}
        {showModuleLink('reporting_analytics') && <button type="button" onClick={() => navigate('/reports')}>Reports <ArrowRight size={14} aria-hidden="true" /></button>}
      </nav>
    </div>
  );
}

function orderStatusTone(status: string) {
  switch (status) {
    case 'Placed': return 'placed';
    case 'Confirmed': return 'confirmed';
    case 'Preparing': return 'preparing';
    case 'Ready': return 'ready';
    case 'OutForDelivery': return 'transit';
    case 'Completed': return 'completed';
    case 'Cancelled': return 'cancelled';
    default: return 'other';
  }
}

function orderStatusLabel(status: string) {
  if (status === 'OutForDelivery') return 'Out for delivery';
  return status.replace(/([a-z])([A-Z])/g, '$1 $2');
}
