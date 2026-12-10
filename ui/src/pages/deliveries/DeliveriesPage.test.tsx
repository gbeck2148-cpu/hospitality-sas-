import type { ReactNode } from 'react';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { DeliveriesPage } from './DeliveriesPage';

const mocks = vi.hoisted(() => ({
  listDeliveries: vi.fn(async () => []),
  listForCreation: vi.fn(async () => []),
  approvedRiders: vi.fn(async () => []),
  riderRequests: vi.fn(async () => []),
  readyDeliveryOrders: vi.fn(async () => [{
    id: 'order-1',
    orderNumber: '804',
    fulfillmentType: 'Delivery',
    status: 'Ready',
    total: 45.5,
    placedAt: '2026-06-10T12:00:00Z',
    customerName: 'Naa Agyeman',
    customerPhone: null,
    paymentMethod: null,
    paymentStatus: 'Paid',
  }]),
}));

vi.mock('../../lib/services', () => ({
  deliveriesApi: {
    list: mocks.listDeliveries,
    listForCreation: mocks.listForCreation,
    approvedRiders: mocks.approvedRiders,
    riderRequests: mocks.riderRequests,
  },
  ordersApi: {
    readyDeliveryOrders: mocks.readyDeliveryOrders,
  },
}));

vi.mock('../../components/shared', () => ({
  ErrorBanner: ({ error }: { error: string }) => <p role="alert">{error}</p>,
  LoadingSpinner: ({ message }: { message?: string }) => <p>{message ?? 'Loading'}</p>,
  EmptyState: ({ title }: { title: string }) => <p>{title}</p>,
  VenueSelector: ({ onChange }: { value: string; onChange: (value: string) => void }) => (
    <button type="button" onClick={() => onChange('venue-1')}>Choose venue</button>
  ),
  useDialogAccessibility: () => undefined,
}));

vi.mock('../venues/VenuesPage', () => ({
  Modal: ({ children, title }: { children: ReactNode; title: string }) => (
    <div role="dialog" aria-label={title}>{children}</div>
  ),
}));

vi.mock('../../components/DeliveryTrackingMap', () => ({
  DeliveryTrackingMap: () => null,
}));

describe('DeliveriesPage', () => {
  afterEach(cleanup);

  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('lets the user select a ready delivery order by its recognizable label', async () => {
    render(<DeliveriesPage />);

    fireEvent.click(screen.getByRole('button', { name: 'Choose venue' }));
    fireEvent.click(await screen.findByRole('button', { name: 'New Delivery' }));

    const orderSelect = await screen.findByLabelText(/Ready delivery order/);
    expect(screen.getByRole('option', {
      name: 'Order #804 · Naa Agyeman · 45.50',
    })).toBeTruthy();

    fireEvent.change(orderSelect, { target: { value: 'order-1' } });
    expect(screen.getByText('Order ID: order-1')).toBeTruthy();
    expect(screen.queryByPlaceholderText('Order ID to deliver')).toBeNull();
  });
});
