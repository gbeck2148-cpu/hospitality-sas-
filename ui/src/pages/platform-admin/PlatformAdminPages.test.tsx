import { StrictMode } from 'react';
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { MemoryRouter, Route, Routes, useLocation, useNavigate } from 'react-router-dom';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { api } from '../../lib/api';
import type { TenantSummary } from '../../lib/platformAdminTypes';
import { PlatformAdminDashboardPage, PlatformAdminTenantsPage } from './PlatformAdminPages';

vi.mock('../../lib/api', () => ({
  api: { get: vi.fn() },
}));

const tenant: TenantSummary = {
  id: 'tenant-1',
  name: 'North Pier',
  subdomain: 'north-pier',
  status: 'active',
  planTier: 'starter',
  venueTypeDefault: null,
  venueCount: 1,
  staffCount: 8,
  createdAt: '2026-03-01T00:00:00Z',
};

const onboardingOptions = {
  venueTypes: ['restaurant'],
  plans: [{ planKey: 'starter', displayName: 'Starter' }],
  currencies: [{ code: 'GHS', name: 'Ghanaian cedi' }],
  timeZones: ['Africa/Accra'],
};

const platformAnalytics = {
  from: '2026-03-01',
  to: '2026-03-30',
  tenantCount: 1,
  activeTenantCount: 1,
  venueCount: 2,
  activeLoginAccountCount: 13,
  growth: [{ date: '2026-03-01', newTenants: 1, newVenues: 1, activeLoginAccountsCreated: 2 }],
  featureAdoption: [{ featureKey: 'pos_orders', enabledTenantCount: 1 }],
  subscriptionSales: [{ date: '2026-03-01', currencyCode: 'GHS', paidAmount: 125, invoiceCount: 1 }],
};

const getTenants = vi.mocked(api.get);

function PlatformAdminRouteHarness() {
  const location = useLocation();
  const navigate = useNavigate();

  return (
    <>
      <Routes>
        <Route path="/admin" element={<PlatformAdminDashboardPage />} />
        <Route path="/admin/tenants" element={<PlatformAdminTenantsPage />} />
      </Routes>
      <output data-testid="location-path">{location.pathname}</output>
      <output data-testid="location-state">{location.state == null ? 'cleared' : 'set'}</output>
      <button type="button" onClick={() => navigate(-1)}>Back</button>
    </>
  );
}

beforeEach(() => {
  vi.resetAllMocks();
  vi.spyOn(console, 'error').mockImplementation(() => {});
  getTenants.mockImplementation((path: string) => {
    if (path === '/platform-admin/tenants/analytics') return Promise.resolve(platformAnalytics) as never;
    if (path === '/platform-admin/tenants/onboarding-options') return Promise.resolve(onboardingOptions) as never;
    return Promise.resolve([tenant]) as never;
  });
});

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

describe('PlatformAdminTenantsPage', () => {
  it('shows a safe error and retries successfully after a failed request', async () => {
    let resolveRetry!: (data: TenantSummary[]) => void;
    const retryResponse = new Promise<TenantSummary[]>(resolve => { resolveRetry = resolve; });
    const failure = new Error('Database internal secret');
    getTenants.mockRejectedValueOnce(failure);
    getTenants.mockImplementationOnce(() => retryResponse);

    render(
      <MemoryRouter>
        <PlatformAdminTenantsPage />
      </MemoryRouter>,
    );

    const alert = await screen.findByRole('alert');
    expect(alert.textContent).toContain('We couldn’t load the tenant list.');
    expect(alert.textContent).not.toContain(failure.message);
    expect(screen.queryByText('No tenants yet')).toBeNull();
    expect(console.error).toHaveBeenCalledWith('Could not load platform tenant list.', failure);

    fireEvent.click(screen.getByRole('button', { name: /retry/i }));
    expect(screen.getByRole('button', { name: /retry/i }).hasAttribute('disabled')).toBe(true);

    await act(async () => { resolveRetry([tenant]); });

    expect(await screen.findByText('North Pier')).toBeTruthy();
  });

  it('shows the empty state only after a successful empty response', async () => {
    getTenants.mockImplementationOnce(async () => []);

    render(
      <MemoryRouter>
        <PlatformAdminTenantsPage />
      </MemoryRouter>,
    );

    expect(await screen.findByText('No tenants yet')).toBeTruthy();
    expect(screen.queryByRole('alert')).toBeNull();
  });

  it('shows active tenant login accounts and paid platform sales separately from staff profiles', async () => {
    render(
      <MemoryRouter initialEntries={['/admin']}>
        <PlatformAdminRouteHarness />
      </MemoryRouter>,
    );

    const activeAccounts = await screen.findByText('Active login accounts');
    expect(activeAccounts.parentElement?.textContent).toContain('13');
    expect(screen.getByRole('heading', { name: 'Platform subscription sales' })).toBeTruthy();
    expect(screen.getByText(/Paid platform invoices only/)).toBeTruthy();
    expect(screen.getByText('Staff profiles')).toBeTruthy();
  });

  it('ignores a response from a superseded request', async () => {
    let resolveStale!: (data: TenantSummary[]) => void;
    let resolveCurrent!: (data: TenantSummary[]) => void;
    const staleResponse = new Promise<TenantSummary[]>(resolve => { resolveStale = resolve; });
    const currentResponse = new Promise<TenantSummary[]>(resolve => { resolveCurrent = resolve; });
    const staleTenant = { ...tenant, id: 'tenant-stale', name: 'Stale tenant' };
    getTenants.mockImplementationOnce(() => staleResponse);
    getTenants.mockImplementationOnce(() => currentResponse);

    render(
      <StrictMode>
        <MemoryRouter>
          <PlatformAdminTenantsPage />
        </MemoryRouter>
      </StrictMode>,
    );

    expect(getTenants).toHaveBeenCalledTimes(2);
    await act(async () => { resolveCurrent([tenant]); });
    expect(await screen.findByText(tenant.name)).toBeTruthy();

    await act(async () => { resolveStale([staleTenant]); });
    expect(screen.queryByText(staleTenant.name)).toBeNull();
    expect(screen.getByText(tenant.name)).toBeTruthy();
  });

  it('opens onboarding from the dashboard, consumes its route intent, and does not reopen after refresh', async () => {
    const { unmount } = render(
      <MemoryRouter initialEntries={['/admin']}>
        <PlatformAdminRouteHarness />
      </MemoryRouter>,
    );

    fireEvent.click(await screen.findByRole('link', { name: /onboard tenant/i }));

    expect(await screen.findByRole('dialog', { name: 'Onboard New Tenant' })).toBeTruthy();
    expect(screen.getByRole('dialog').contains(document.activeElement)).toBe(true);
    expect(screen.getByTestId('location-state').textContent).toBe('cleared');
    expect(screen.getByTestId('location-path').textContent).toBe('/admin/tenants');

    fireEvent.keyDown(document, { key: 'Escape' });

    expect(screen.queryByRole('dialog')).toBeNull();
    expect(screen.getByRole('button', { name: 'Onboard Tenant' })).toBe(document.activeElement);
    expect(screen.getByTestId('location-path').textContent).toBe('/admin/tenants');

    fireEvent.click(screen.getByRole('button', { name: 'Back' }));
    expect(await screen.findByRole('heading', { name: 'Platform health' })).toBeTruthy();

    unmount();
    getTenants.mockResolvedValueOnce([tenant]);
    render(
      <MemoryRouter initialEntries={['/admin/tenants']}>
        <PlatformAdminTenantsPage />
      </MemoryRouter>,
    );

    expect(await screen.findByText(tenant.name)).toBeTruthy();
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('opens onboarding from the directory button, traps focus, and restores focus on Escape', async () => {
    getTenants
      .mockResolvedValueOnce([tenant])
      .mockResolvedValueOnce(onboardingOptions);

    render(
      <MemoryRouter initialEntries={['/admin/tenants']}>
        <PlatformAdminTenantsPage />
      </MemoryRouter>,
    );

    const trigger = await screen.findByRole('button', { name: 'Onboard Tenant' });
    trigger.focus();
    fireEvent.click(trigger);

    const dialog = await screen.findByRole('dialog', { name: 'Onboard New Tenant' });
    expect(dialog.contains(document.activeElement)).toBe(true);

    const submit = dialog.querySelector<HTMLButtonElement>('button[type="submit"]');
    if (!submit) throw new Error('Onboarding submit button was not rendered.');
    submit.focus();
    fireEvent.keyDown(submit, { key: 'Tab' });
    expect(dialog.querySelector('button[aria-label="Close dialog"]')).toBe(document.activeElement);

    fireEvent.keyDown(document, { key: 'Escape' });

    expect(screen.queryByRole('dialog')).toBeNull();
    expect(trigger).toBe(document.activeElement);
  });

  it('still opens dashboard onboarding when the tenant directory request fails', async () => {
    let tenantListRequests = 0;
    getTenants.mockImplementation((path: string) => {
      if (path === '/platform-admin/tenants/analytics') return Promise.resolve(platformAnalytics) as never;
      if (path === '/platform-admin/tenants/onboarding-options') return Promise.resolve(onboardingOptions) as never;
      tenantListRequests++;
      return tenantListRequests === 1
        ? Promise.resolve([tenant]) as never
        : Promise.reject(new Error('Directory unavailable')) as never;
    });

    render(
      <MemoryRouter initialEntries={['/admin']}>
        <PlatformAdminRouteHarness />
      </MemoryRouter>,
    );

    fireEvent.click(await screen.findByRole('link', { name: /onboard tenant/i }));

    const dialog = await screen.findByRole('dialog', { name: 'Onboard New Tenant' });
    expect(dialog.contains(document.activeElement)).toBe(true);

    fireEvent.keyDown(document, { key: 'Escape' });

    expect(screen.queryByRole('dialog')).toBeNull();
    expect(screen.getByRole('button', { name: 'Onboard Tenant' })).toBe(document.activeElement);
  });
});
