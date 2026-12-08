import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { api } from '../../lib/api';
import { PlatformAdminBillingPage } from './PlatformAdminBillingPage';

vi.mock('../../lib/api', () => ({
  api: { fetchRaw: vi.fn() },
}));

vi.mock('../../hooks/usePlatformAdminAuth', () => ({
  usePlatformAdminAuth: () => ({ admin: { role: 'PlatformAdmin' } }),
}));

vi.mock('../../components/shared', () => ({
  confirmAction: vi.fn(async () => true),
}));

const subscription = {
  id: 'subscription-1',
  tenantId: 'tenant-1',
  tenantName: 'North Pier',
  subdomain: 'north-pier',
  planKey: 'starter',
  planName: 'Starter',
  status: 'active',
  billingCycle: 'monthly',
  amount: 25,
  currency: 'GHS',
  currentPeriodStart: '2026-01-01T00:00:00Z',
  currentPeriodEnd: '2026-02-01T00:00:00Z',
  cancelledAt: null,
  lastPaymentAt: null,
  tenantPaymentMethod: null,
  tenantPaymentPhone: null,
  createdAt: '2026-01-01T00:00:00Z',
};

function response(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status });
}

beforeEach(() => {
  vi.clearAllMocks();
  vi.mocked(api.fetchRaw).mockImplementation(async (input, init) => {
    const url = String(input);
    if (url.endsWith('/platform-admin/subscriptions/plans')) return response([]);
    if (url.endsWith('/platform-admin/subscriptions')) return response([subscription]);
    if (url.endsWith('/platform-admin/subscriptions/modules')) return response([]);
    if (url.endsWith('/platform-admin/subscriptions/bundles')) return response([]);
    if (url.endsWith('/platform-admin/subscriptions/invoices')) return response([]);
    if (url.endsWith('/platform-admin/subscriptions/billing-config')) return response({}, 404);
    if (url.endsWith('/settlement-balances')) return response({
      collectionAccountId: 'collection',
      collectionBalance: 0,
      collectionAvailableBalance: 0,
      collectionCurrency: 'GHS',
      payoutAccountId: 'payout',
      payoutBalance: 0,
      payoutAvailableBalance: 0,
      payoutCurrency: 'GHS',
    });
    if (url.includes('/payouts?limit=50') || url.includes('/transfers?limit=50')) return response([]);
    if (url.endsWith('/platform-admin/subscriptions/billing-config/beneficiary')) return response({});
    if (url.endsWith('/cancel') && init?.method === 'POST') return response({});
    return response({});
  });
});

afterEach(() => {
  cleanup();
});

describe('PlatformAdminBillingPage', () => {
  it('loads shared resources once, reuses them across tab switches, and refreshes after a mutation', async () => {
    render(<PlatformAdminBillingPage />);

    expect(await screen.findByText('North Pier')).toBeTruthy();
    expect(api.fetchRaw).toHaveBeenCalledTimes(4);

    fireEvent.click(screen.getByRole('tab', { name: 'Plans' }));
    fireEvent.click(screen.getByRole('tab', { name: 'Subscriptions' }));

    expect(api.fetchRaw).toHaveBeenCalledTimes(4);

    fireEvent.click(screen.getByTitle('Cancel subscription'));

    await waitFor(() => expect(api.fetchRaw).toHaveBeenCalledTimes(6));
    const lastRequests = vi.mocked(api.fetchRaw).mock.calls.slice(-2);
    expect(String(lastRequests[0]?.[0])).toContain('/platform-admin/subscriptions/subscription-1/cancel');
    expect(lastRequests[0]?.[1]?.method).toBe('POST');
    expect(String(lastRequests[1]?.[0])).toContain('/platform-admin/subscriptions');
    expect(lastRequests[1]?.[1]?.method ?? 'GET').toBe('GET');
  });

  it('loads tab-specific resources on first use and caches them on revisits', async () => {
    render(<PlatformAdminBillingPage />);
    expect(await screen.findByText('North Pier')).toBeTruthy();
    expect(api.fetchRaw).toHaveBeenCalledTimes(4);

    fireEvent.click(screen.getByRole('tab', { name: 'Invoices' }));
    await waitFor(() => expect(api.fetchRaw).toHaveBeenCalledTimes(5));

    fireEvent.click(screen.getByRole('tab', { name: 'Billing Config' }));
    await waitFor(() => expect(api.fetchRaw).toHaveBeenCalledTimes(7));

    fireEvent.click(screen.getByRole('tab', { name: 'Invoices' }));
    fireEvent.click(screen.getByRole('tab', { name: 'Billing Config' }));
    expect(api.fetchRaw).toHaveBeenCalledTimes(7);
  });

  it('shares billing configuration with Transactions without reloading it on tab revisits', async () => {
    render(<PlatformAdminBillingPage />);
    expect(await screen.findByText('North Pier')).toBeTruthy();
    expect(api.fetchRaw).toHaveBeenCalledTimes(4);

    fireEvent.click(screen.getByRole('tab', { name: 'Transactions' }));
    await screen.findByText('Platform transactions');
    await waitFor(() => expect(api.fetchRaw).toHaveBeenCalledTimes(9));

    fireEvent.click(screen.getByRole('tab', { name: 'Billing Config' }));
    await waitFor(() => expect(api.fetchRaw).toHaveBeenCalledTimes(10));

    fireEvent.click(screen.getByRole('tab', { name: 'Transactions' }));
    expect(api.fetchRaw).toHaveBeenCalledTimes(10);
  });

  it('keeps successful tabs available when a shared resource fails and retries the failed resource', async () => {
    let moduleFailures = 2;
    vi.mocked(api.fetchRaw).mockImplementation(async input => {
      const url = String(input);
      if (url.endsWith('/platform-admin/subscriptions/modules') && moduleFailures > 0) {
        moduleFailures -= 1;
        return response({ error: 'Modules temporarily unavailable' }, 503);
      }
      if (url.endsWith('/platform-admin/subscriptions/plans')) return response([]);
      if (url.endsWith('/platform-admin/subscriptions')) return response([subscription]);
      if (url.endsWith('/platform-admin/subscriptions/modules')) return response([]);
      if (url.endsWith('/platform-admin/subscriptions/bundles')) return response([]);
      return response({});
    });

    render(<PlatformAdminBillingPage />);
    expect(await screen.findByText('North Pier')).toBeTruthy();
    expect(screen.queryByRole('alert')).toBeNull();

    fireEvent.click(screen.getByRole('tab', { name: 'Plans' }));
    expect((await screen.findByRole('alert')).textContent).toContain('Modules temporarily unavailable');

    fireEvent.click(screen.getByRole('button', { name: 'Retry' }));
    await waitFor(() => expect(api.fetchRaw).toHaveBeenCalledTimes(6));
    expect(await screen.findByRole('heading', { name: 'Create subscription plan' })).toBeTruthy();
  });
});
