import { Link, NavLink, useLocation } from 'react-router-dom';
import {
  LayoutDashboard, Building2, Users, CalendarClock,
  Clock, CalendarOff, Package, UtensilsCrossed, ChefHat, ShoppingCart,
  CreditCard, Wallet, CalendarCheck, UsersRound, Armchair, BarChart3,
  Settings, ClipboardList, LogOut, ChevronDown, X, Menu, Timer, ShieldCheck,
  UserCircle, Award, Gift, Truck, Percent, Soup, Bell, BookOpen, UserCheck, Store, BedDouble, Plug, Receipt, Tag, Layers, BadgePercent, ShoppingBag, Upload, Bot, Compass, Handshake
} from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { useAuth } from '../../hooks/useAuth';
import { useEntitlements } from '../../hooks/useEntitlements';
import { useMyPermissions } from '../../hooks/useMyPermissions';
import { NotificationBell } from './NotificationBell';
import { ThemeToggle } from '../shared/ThemeToggle';
import { GlobalSearch } from './GlobalSearch';
import { useIsCompactNavigation } from '../../hooks/useIsCompactNavigation';

interface NavItem {
  to: string;
  label: string;
  icon: React.ReactNode;
  permissionControllers?: string[];
  permissionActions?: { controller: string; action: string; httpMethod?: string }[];
  moduleKey?: string;
  children?: { to: string; label: string; moduleKey?: string; permissionControllers?: string[] }[];
}

const navGroups: { label: string; items: NavItem[] }[] = [
  {
    label: 'Workspace',
    items: [
      { to: '/', label: 'Dashboard', icon: <LayoutDashboard size={20} />, permissionControllers: ['Reporting'] },
      { to: '/venues', label: 'Venues', icon: <Building2 size={20} />, permissionControllers: ['Venues'] },
    ],
  },
  {
    label: 'Team',
    items: [
      { to: '/staff', label: 'Staff', icon: <Users size={20} />, permissionControllers: ['StaffMembers'], moduleKey: 'staff_hr_access' },
      { to: '/settings/users', label: 'User Access', icon: <UserCheck size={20} />, permissionActions: [{ controller: 'TenantJobRolePermissions', action: 'ListRoles' }, { controller: 'Auth', action: 'ListUsers' }, { controller: 'Auth', action: 'InviteUser', httpMethod: 'POST' }], moduleKey: 'staff_hr_access' },
      {
        to: '/scheduling', label: 'Scheduling', icon: <CalendarClock size={20} />,
        moduleKey: 'time_scheduling_attendance',
        permissionControllers: ['OperationalShifts', 'ShiftAssignments', 'ShiftSwaps'],
        children: [
          { to: '/scheduling/shifts', label: 'Shift Assignments', permissionControllers: ['ShiftAssignments'] },
          { to: '/scheduling/templates', label: 'Shift Templates', permissionControllers: ['OperationalShifts'] },
          { to: '/scheduling/swaps', label: 'Shift Swaps', permissionControllers: ['ShiftSwaps'] },
        ],
      },
      { to: '/time-clock', label: 'Time Clock', icon: <Clock size={20} />, permissionControllers: ['TimeClock'], moduleKey: 'time_scheduling_attendance' },
      { to: '/time-off', label: 'Time Off', icon: <CalendarOff size={20} />, permissionControllers: ['TimeOff'], moduleKey: 'time_scheduling_attendance' },
    ],
  },
  {
    label: 'Operations',
    items: [
      { to: '/inventory', label: 'Inventory', icon: <Package size={20} />, permissionControllers: ['Inventory', 'InventoryCounts'], moduleKey: 'inventory_stock' },
      { to: '/inventory/categories', label: 'Inventory Categories', icon: <Layers size={20} />, permissionControllers: ['InventoryCategories'], moduleKey: 'inventory_stock' },
      { to: '/catalog/imports', label: 'Catalog Imports', icon: <Upload size={20} />, permissionControllers: ['Inventory', 'InventoryCategories', 'MenuItems', 'MenuCategories', 'ContractMealPlans'] },
      { to: '/menu', label: 'Menu Items', icon: <UtensilsCrossed size={20} />, permissionControllers: ['MenuItems'], moduleKey: 'menu_catalog' },
      { to: '/menu/categories', label: 'Menu Categories', icon: <Tag size={20} />, permissionControllers: ['MenuCategories'], moduleKey: 'menu_catalog' },
      { to: '/kitchen', label: 'Kitchen', icon: <ChefHat size={20} />, permissionControllers: ['Kitchen'], moduleKey: 'kitchen_kds' },
      { to: '/orders', label: 'Orders', icon: <ShoppingCart size={20} />, permissionControllers: ['Orders'], moduleKey: 'pos_orders' },
      { to: '/automations', label: 'Automations', icon: <Bot size={20} />, permissionControllers: ['Automations'] },
      { to: '/tables', label: 'Dining Tables', icon: <Armchair size={20} />, permissionControllers: ['DiningTables', 'DiningSections'], moduleKey: 'tables_reservations' },
      { to: '/reservations', label: 'Reservations', icon: <CalendarCheck size={20} />, permissionControllers: ['Reservations'], moduleKey: 'tables_reservations' },
      { to: '/waitlist', label: 'Waitlist', icon: <UsersRound size={20} />, permissionControllers: ['Waitlist'], moduleKey: 'tables_reservations' },
      { to: '/suppliers', label: 'Suppliers', icon: <Package size={20} />, permissionControllers: ['Suppliers'], moduleKey: 'procurement_suppliers' },
      { to: '/hotel', label: 'Hotel PMS', icon: <BedDouble size={20} />, permissionControllers: ['HotelPms'], moduleKey: 'hotel_pms' },
      { to: '/tourism', label: 'Tourism', icon: <Compass size={20} />, permissionActions: [{ controller: 'Tourism', action: 'Dashboard', httpMethod: 'GET' }], moduleKey: 'tourism_erp' },
      { to: '/tourism-partner', label: 'Tourism Partners', icon: <Handshake size={20} />, permissionControllers: ['TourismPartner'], moduleKey: 'tourism_erp' },
      { to: '/deliveries', label: 'Deliveries', icon: <Truck size={20} />, permissionControllers: ['Deliveries'], moduleKey: 'delivery_fulfillment' },
    ],
  },
  {
    label: 'Guests & commerce',
    items: [
      { to: '/customers', label: 'Customers', icon: <UserCircle size={20} />, permissionControllers: ['Customers'], moduleKey: 'crm_loyalty_giftcards' },
      { to: '/customer-communications', label: 'Customer Communications', icon: <Bell size={20} />, permissionControllers: ['Customers'], moduleKey: 'crm_loyalty_giftcards' },
      { to: '/loyalty', label: 'Loyalty', icon: <Award size={20} />, permissionControllers: ['Loyalty'], moduleKey: 'crm_loyalty_giftcards' },
      { to: '/gift-cards', label: 'Gift Cards', icon: <Gift size={20} />, permissionControllers: ['GiftCards'], moduleKey: 'crm_loyalty_giftcards' },
      { to: '/promotions', label: 'Promotions', icon: <BadgePercent size={20} />, permissionControllers: ['Promotions'], moduleKey: 'crm_loyalty_giftcards' },
      { to: '/payments', label: 'Payments', icon: <CreditCard size={20} />, permissionControllers: ['Payments'], moduleKey: 'pos_orders' },
      { to: '/meal-booking', label: 'Meal Booking', icon: <Soup size={20} />, permissionControllers: ['ContractEntities', 'MealPortal', 'ContractMealPlans', 'MealTypeOptions'], moduleKey: 'corporate_meal_portal' },
      { to: '/storefront/registrations', label: 'Storefront Signups', icon: <UserCheck size={20} />, permissionControllers: ['StorefrontRegistrationFiles', 'StorefrontAdmin'], moduleKey: 'storefront_online_ordering' },
      { to: '/storefront', label: 'Storefront Dashboard', icon: <Store size={20} />, permissionControllers: ['StorefrontAdmin'], moduleKey: 'storefront_online_ordering' },
      { to: '/storefront/operations', label: 'Storefront Operations', icon: <ShoppingBag size={20} />, permissionControllers: ['StorefrontAdmin', 'StorefrontOrders'], moduleKey: 'storefront_online_ordering' },
      { to: '/storefront/operations?tab=setup', label: 'Storefront Setup', icon: <Store size={20} />, permissionActions: [{ controller: 'StorefrontSettings', action: 'Put', httpMethod: 'PUT' }], moduleKey: 'storefront_online_ordering' },
    ],
  },
  {
    label: 'Finance & reporting',
    items: [
      { to: '/transactions', label: 'Transactions', icon: <Receipt size={20} />, permissionControllers: ['TenantPaymentAccounts'], moduleKey: 'finance_accounting' },
      { to: '/payroll', label: 'Payroll', icon: <Wallet size={20} />, permissionControllers: ['Payroll'], moduleKey: 'payroll_compliance' },
      { to: '/finance', label: 'Finance', icon: <BookOpen size={20} />, permissionControllers: ['Finance'], moduleKey: 'finance_accounting' },
      { to: '/tax-rates', label: 'Tax Rates', icon: <Percent size={20} />, permissionControllers: ['TaxRates'], moduleKey: 'finance_accounting' },
      { to: '/reports', label: 'Reports', icon: <BarChart3 size={20} />, permissionControllers: ['Reporting'], moduleKey: 'reporting_analytics' },
    ],
  },
  {
    label: 'Administration',
    items: [
      { to: '/audit-log', label: 'Audit Log', icon: <ClipboardList size={20} />, permissionControllers: ['AuditLogs'], moduleKey: 'audit_compliance_logs' },
      { to: '/settings/integrations', label: 'Integrations', icon: <Plug size={20} />, permissionControllers: ['WebhookSubscriptions', 'StorefrontChannels'] },
      { to: '/settings/billing', label: 'Subscription & Billing', icon: <Receipt size={20} /> },
      { to: '/settings', label: 'Settings', icon: <Settings size={20} />, permissionActions: [{ controller: 'TaxRates', action: 'List' }] },
      { to: '/settings/security', label: 'Security', icon: <ShieldCheck size={20} />, permissionControllers: ['Mfa', 'OAuth'] },
      { to: '/settings/notifications', label: 'Notifications', icon: <Bell size={20} />, permissionControllers: ['Notifications'] },
    ],
  },
];

const navItems = navGroups.flatMap(group => group.items);

export function Sidebar({ open, onClose }: { open: boolean; onClose: () => void }) {
  const { user, logout } = useAuth();
  const { loading: entitlementsLoading, hasModule } = useEntitlements();
  const { loading: permissionsLoading, error: permissionsError, canAccessController, canAccessAction } = useMyPermissions();
  const location = useLocation();
  const [expandedGroups, setExpandedGroups] = useState<string[]>([]);
  const isCompactNavigation = useIsCompactNavigation();
  const closeButtonRef = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (!open || !isCompactNavigation) return;
    closeButtonRef.current?.focus();
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key !== 'Escape') return;
      event.preventDefault();
      onClose();
      requestAnimationFrame(() => document.getElementById('tenant-navigation-toggle')?.focus());
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [open, isCompactNavigation, onClose]);

  const closeNavigation = () => {
    onClose();
    if (isCompactNavigation) {
      requestAnimationFrame(() => document.getElementById('tenant-navigation-toggle')?.focus());
    }
  };

  useEffect(() => {
    const activeGroup = navItems.find(item => item.children?.some(child => location.pathname.startsWith(child.to)));
    if (activeGroup) setExpandedGroups(previous => previous.includes(activeGroup.label) ? previous : [...previous, activeGroup.label]);
  }, [location.pathname]);

  const toggleGroup = (label: string) => {
    setExpandedGroups(prev =>
      prev.includes(label) ? prev.filter(g => g !== label) : [...prev, label]
    );
  };

  const isActive = (to: string) => {
    if (to === '/') return location.pathname === '/';
    if (to === '/meal-booking') return location.pathname.startsWith(to);
    if (to.includes('?')) {
      const [path, search] = to.split('?');
      return location.pathname === path && location.search === `?${search}`;
    }
    if (to === '/storefront/operations' && location.search === '?tab=setup') return false;
    return location.pathname === to;
  };

  const isGroupActive = (item: NavItem) => {
    if (item.children) {
      return item.children.some(c => location.pathname.startsWith(c.to));
    }
    return isActive(item.to);
  };

  const filteredGroups = navGroups
    .map(group => ({
      ...group,
      items: group.items.filter(item => {
        if (item.to === '/settings/billing') {
          return user?.role === 'Owner' || user?.role === 'Manager';
        }
        if (item.moduleKey && (entitlementsLoading || !hasModule(item.moduleKey))) return false;
        if (!user || permissionsLoading || permissionsError) return false;
        if (item.permissionActions) {
          return item.permissionActions.some(action => canAccessAction(action.controller, action.action, action.httpMethod));
        }
        return !!item.permissionControllers && canAccessController(item.permissionControllers);
      }),
    }))
    .filter(group => group.items.length > 0);

  return (
    <>
      {open && (
        <button
          type="button"
          aria-label="Close navigation"
          className="fixed inset-0 z-40 cursor-default bg-black/50 lg:hidden"
          onClick={closeNavigation}
        />
      )}
      <aside
        id="tenant-navigation"
        aria-label="Workspace navigation"
        aria-hidden={isCompactNavigation && !open}
        inert={isCompactNavigation && !open}
        className={`fixed left-0 top-0 z-50 flex h-dvh w-64 shrink-0 flex-col bg-brand-950 text-white transition-transform duration-200 ease-in-out lg:static lg:z-0 lg:translate-x-0 ${open ? 'translate-x-0' : '-translate-x-full'}`}
      >
        <div className="flex h-16 shrink-0 items-center justify-between border-b border-white/10 px-4">
          <div className="flex items-center gap-2">
            <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-brand-600">
              <ClipboardList size={18} className="text-white" />
            </div>
            <span className="text-lg font-bold tracking-tight">HospitalityOS</span>
          </div>
          <button ref={closeButtonRef} type="button" onClick={closeNavigation} aria-label="Close navigation" className="inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg text-gray-300 transition-colors hover:bg-white/10 hover:text-white focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-300 lg:hidden">
            <X size={20} />
          </button>
        </div>

        <nav aria-label="Main" className="min-h-0 flex-1 space-y-5 overflow-y-auto overscroll-contain px-3 py-4">
          {filteredGroups.map(group => (
            <section key={group.label} aria-label={group.label} className="space-y-1">
              <h2 className="px-3 pb-1 text-[11px] font-semibold uppercase tracking-[0.12em] text-gray-300">
                {group.label}
              </h2>
              {group.items.map(item => {
                const groupId = `nav-group-${item.to.replace(/[^a-z0-9]+/gi, '-')}`;
                const isExpanded = expandedGroups.includes(item.label);

                return (
                  <div key={item.label}>
                    {item.children ? (
                      <>
                        <button
                          type="button"
                          onClick={() => toggleGroup(item.label)}
                          aria-expanded={isExpanded}
                          aria-controls={groupId}
                          className={`flex min-h-11 w-full items-center justify-between rounded-lg px-3 py-2.5 text-sm font-medium transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-300 ${
                            isGroupActive(item) ? 'bg-brand-600 text-white' : 'text-gray-300 hover:bg-white/10 hover:text-white'
                          }`}
                        >
                          <span className="flex items-center gap-3">
                            {item.icon}
                            {item.label}
                          </span>
                          <ChevronDown size={16} className={`transition-transform ${isExpanded ? 'rotate-180' : ''}`} />
                        </button>
                        <div id={groupId} hidden={!isExpanded} className="ml-11 mt-1 space-y-1">
                          {item.children
                            .filter(child => !child.moduleKey || (!entitlementsLoading && hasModule(child.moduleKey)))
                            .filter(child => !!child.permissionControllers && canAccessController(child.permissionControllers))
                            .map(child => (
                              <NavLink
                                key={child.to}
                                to={child.to}
                                onClick={closeNavigation}
                                className={`flex min-h-11 items-center justify-between rounded-lg px-3 py-2 text-sm transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-300 ${
                                  isActive(child.to) ? 'bg-white/15 text-white' : 'text-gray-300 hover:bg-white/10 hover:text-white'
                                }`}
                              >
                                <span>{child.label}</span>
                              </NavLink>
                            ))}
                        </div>
                      </>
                    ) : (
                      <NavLink
                        to={item.to}
                        onClick={closeNavigation}
                        className={`flex min-h-11 items-center gap-3 rounded-lg px-3 py-2.5 text-sm font-medium transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-300 ${
                          isActive(item.to) ? 'bg-brand-600 text-white' : 'text-gray-300 hover:bg-white/10 hover:text-white'
                        }`}
                      >
                        {item.icon}
                        <span className="flex-1">{item.label}</span>
                      </NavLink>
                    )}
                  </div>
                );
              })}
            </section>
          ))}
        </nav>

        <div className="shrink-0 border-t border-white/10 p-3">
          <div className="flex items-center justify-between px-3 py-2">
            <div className="min-w-0">
              <p className="text-sm font-medium text-white truncate">{user?.email}</p>
            </div>
            <button type="button" onClick={logout} aria-label="Sign out" className="inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg text-gray-300 transition-colors hover:bg-white/10 hover:text-red-300 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-300">
              <LogOut size={18} />
            </button>
          </div>
        </div>
      </aside>
    </>
  );
}

export function Header({ onMenuToggle, menuOpen }: { onMenuToggle: () => void; menuOpen: boolean }) {
  const { user, profilePhotoUrl } = useAuth();
  const location = useLocation();

  const getPageTitle = () => {
    const path = location.pathname;
    if (path === '/') return 'Dashboard';
    const item = navItems
      .filter(i => i.to !== '/' && (path === i.to || path.startsWith(`${i.to}/`)))
      .sort((a, b) => b.to.length - a.to.length)[0];
    if (item?.children) {
      const child = item.children.find(c => path.startsWith(c.to));
      return child?.label || item.label;
    }
    return item?.label || 'Page';
  };

  return (
    <header className="sticky top-0 z-30 flex h-16 items-center justify-between border-b border-gray-200 bg-white px-3 sm:px-4 lg:px-8">
      <div className="flex min-w-0 items-center gap-2 sm:gap-4">
        <button
          type="button"
          id="tenant-navigation-toggle"
          onClick={onMenuToggle}
          aria-label="Open navigation menu"
          aria-controls="tenant-navigation"
          aria-expanded={menuOpen}
          className="inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg text-gray-600 hover:bg-gray-100 hover:text-gray-900 lg:hidden"
        >
          <Menu size={24} />
        </button>
        <h1 className="min-w-0 truncate text-lg font-semibold text-gray-900 sm:text-xl">{getPageTitle()}</h1>
      </div>
      <div className="flex shrink-0 items-center gap-1 sm:gap-2 lg:gap-4">
        <GlobalSearch scope="tenant" />
        <div className="hidden sm:flex items-center gap-2 px-3 py-1.5 bg-gray-100 rounded-lg">
          <Timer size={14} className="text-gray-500" />
          <span className="text-sm text-gray-600">{new Date().toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric' })}</span>
        </div>
        <ThemeToggle />
        <NotificationBell />
        <Link
          to="/settings/profile"
          aria-label="Profile settings"
          title="Profile settings"
          className="flex h-11 w-11 items-center justify-center overflow-hidden rounded-full bg-brand-100 text-sm font-medium text-brand-700 ring-1 ring-gray-200"
        >
          {profilePhotoUrl
            ? <img src={profilePhotoUrl} alt="" className="h-full w-full object-cover" />
            : user?.email?.[0]?.toUpperCase()}
        </Link>
      </div>
    </header>
  );
}
