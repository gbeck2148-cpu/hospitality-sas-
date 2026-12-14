import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { TourismFleetPanel } from './TourismFleetPanel';

const mocks = vi.hoisted(() => ({
  canAccessAction: vi.fn(() => true),
  departures: vi.fn(async () => [{
    id: 'departure-1',
    packageId: 'package-1',
    packageCode: 'COAST-3D',
    packageName: 'Coastal Heritage Tour',
    startsOn: '2026-07-10',
    endsOn: '2026-07-12',
    minimumTravelers: 1,
    capacity: 12,
    reservedTravelers: 4,
    status: 'Draft',
    currencyCode: 'GHS',
    pricePerTraveler: 300,
    costBudget: 2000,
    createdAt: '2026-06-01T10:00:00Z',
    updatedAt: '2026-06-01T10:00:00Z',
  }]),
  vehicles: vi.fn(async () => [{
    id: 'vehicle-1',
    registration: 'GT 1234-25',
    make: 'Toyota',
    model: 'Hiace',
    type: 'Van',
    status: 'Active',
    seatingCapacity: 15,
  }]),
  drivers: vi.fn(async () => [{
    id: 'driver-1',
    staffMemberId: 'staff-1',
    staffMemberName: 'Ama Mensah',
    staffMemberIsActive: true,
    externalName: null,
    licenceClass: 'D',
    licenceExpiresOn: '2027-01-01',
    status: 'Active',
  }]),
  resourceAssignments: vi.fn(async () => []),
  assignResource: vi.fn(async () => ({ id: 'assignment-1' })),
}));

vi.mock('../../hooks/useMyPermissions', () => ({
  useMyPermissions: () => ({ canAccessAction: mocks.canAccessAction }),
}));

vi.mock('../../lib/services', () => ({
  fleetApi: {
    vehicles: mocks.vehicles,
    drivers: mocks.drivers,
  },
  tourismApi: {
    departures: mocks.departures,
    vehicles: mocks.vehicles,
    drivers: mocks.drivers,
    packages: vi.fn(async () => []),
    fleetDriverStaff: vi.fn(async () => []),
    createDeparture: vi.fn(async () => ({ id: 'departure-1' })),
    resourceAssignments: mocks.resourceAssignments,
    assignResource: mocks.assignResource,
  },
}));

describe('TourismFleetPanel', () => {
  afterEach(cleanup);

  beforeEach(() => {
    vi.clearAllMocks();
    mocks.canAccessAction.mockReturnValue(true);
    mocks.resourceAssignments.mockResolvedValue([]);
    mocks.assignResource.mockResolvedValue({ id: 'assignment-1' });
  });

  it('shows tenant fleet and assigns an eligible driver to a departure', async () => {
    render(<TourismFleetPanel />);

    expect(await screen.findByText('GT 1234-25')).toBeTruthy();
    expect(await screen.findByText('Ama Mensah')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Manage transport' }));
    expect(await screen.findByRole('heading', { name: 'Transport for Coastal Heritage Tour' })).toBeTruthy();

    fireEvent.change(screen.getByLabelText('Driver'), { target: { value: 'driver-1' } });
    fireEvent.click(screen.getByRole('button', { name: 'Save driver' }));

    await waitFor(() => expect(mocks.assignResource).toHaveBeenCalledWith('departure-1', {
      resourceRole: 'Driver',
      staffMemberId: null,
      fleetDriverId: 'driver-1',
      fleetVehicleId: null,
    }));
    expect(await screen.findByRole('status')).toBeTruthy();
  });
});
