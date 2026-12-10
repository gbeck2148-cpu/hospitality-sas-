import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { TourismPackagesPanel } from './TourismPackagesPanel';

const mocks = vi.hoisted(() => ({
  canAccessAction: vi.fn((_controller: string, _action: string, _httpMethod?: string) => true),
  listPackages: vi.fn(async () => []),
  listDestinations: vi.fn(async () => []),
  savePackage: vi.fn(async () => ({ id: 'package-1' })),
  createDestination: vi.fn(async () => ({ id: 'destination-2' })),
  uploadDestinationImage: vi.fn(async () => ({ fileId: 'image-1', url: '/uploads/image-1.jpg' })),
  packageQuery: {
    data: [] as {
      id: string;
      destinationId: string;
      code: string;
      name: string;
      description: string | null;
      status: string;
      durationDays: number;
      currencyCode: string;
      createdAt: string;
      updatedAt: string;
    }[],
    loading: false,
    error: null as string | null,
    refresh: vi.fn(async () => {}),
  },
  destinationQuery: {
    data: [{
      id: 'destination-1',
      name: 'Cape Coast',
      countryCode: 'GH',
      description: null,
      isActive: true,
    }] as {
      id: string;
      name: string;
      countryCode: string | null;
      description: string | null;
      isActive: boolean;
    }[],
    loading: false,
    error: null as string | null,
    refresh: vi.fn(async () => {}),
  },
}));

vi.mock('../../hooks/useMyPermissions', () => ({
  useMyPermissions: () => ({ canAccessAction: mocks.canAccessAction }),
}));

vi.mock('../../hooks/useApi', () => ({
  useApi: (fetcher: unknown) => fetcher === mocks.listPackages ? mocks.packageQuery : mocks.destinationQuery,
}));

vi.mock('../../lib/services', () => ({
  tourismApi: {
    packages: mocks.listPackages,
    destinations: mocks.listDestinations,
    savePackage: mocks.savePackage,
    createDestination: mocks.createDestination,
    uploadDestinationImage: mocks.uploadDestinationImage,
  },
}));

describe('TourismPackagesPanel', () => {
  afterEach(cleanup);

  beforeEach(() => {
    vi.clearAllMocks();
    mocks.canAccessAction.mockImplementation(() => true);
    mocks.savePackage.mockResolvedValue({ id: 'package-1' });
    mocks.createDestination.mockResolvedValue({ id: 'destination-2' });
    mocks.uploadDestinationImage.mockResolvedValue({ fileId: 'image-1', url: '/uploads/image-1.jpg' });
    mocks.packageQuery.data = [];
    mocks.packageQuery.loading = false;
    mocks.packageQuery.error = null;
    mocks.destinationQuery.data = [{
      id: 'destination-1',
      name: 'Cape Coast',
      countryCode: 'GH',
      description: null,
      isActive: true,
    }];
    mocks.destinationQuery.loading = false;
    mocks.destinationQuery.error = null;
  });

  it('creates a draft package using the selected tenant destination', async () => {
    render(<TourismPackagesPanel />);

    fireEvent.click(screen.getByRole('button', { name: 'New package' }));
    fireEvent.change(screen.getByLabelText('Destination'), { target: { value: 'destination-1' } });
    fireEvent.change(screen.getByLabelText('Package name'), { target: { value: 'Coastal Heritage Tour' } });
    fireEvent.change(screen.getByLabelText('Package code'), { target: { value: 'coast-3d' } });
    fireEvent.change(screen.getByLabelText('Duration (days)'), { target: { value: '3' } });
    fireEvent.change(screen.getByLabelText('Currency code'), { target: { value: 'ghs' } });
    fireEvent.submit(screen.getByRole('form', { name: 'Create tour package' }));

    expect(await screen.findByText('Draft package "Coastal Heritage Tour" created.')).toBeTruthy();
    expect(mocks.savePackage).toHaveBeenCalledWith({
      destinationId: 'destination-1',
      code: 'coast-3d',
      name: 'Coastal Heritage Tour',
      description: null,
      durationDays: 3,
      currencyCode: 'GHS',
    });
    expect(mocks.packageQuery.refresh).toHaveBeenCalledOnce();
  });

  it('lets package creators add a destination when none are active', async () => {
    mocks.destinationQuery.data = [];
    render(<TourismPackagesPanel />);

    fireEvent.click(screen.getByRole('button', { name: 'New package' }));
    fireEvent.click(screen.getByRole('button', { name: 'Add destination' }));
    fireEvent.change(screen.getByLabelText('Destination name'), { target: { value: 'Kakum National Park' } });
    fireEvent.change(screen.getByLabelText(/Country code/), { target: { value: 'gh' } });
    fireEvent.submit(screen.getByRole('form', { name: 'Add tourism destination' }));

    expect(await screen.findByText('Destination "Kakum National Park" added.')).toBeTruthy();
    expect(mocks.createDestination).toHaveBeenCalledWith({
      name: 'Kakum National Park',
      countryCode: 'GH',
      description: null,
    });
    expect((screen.getByLabelText('Destination') as HTMLSelectElement).value).toBe('destination-2');
  });

  it('uploads a destination image and associates the tenant-owned file with the new destination', async () => {
    Object.defineProperty(URL, 'createObjectURL', { configurable: true, value: vi.fn(() => 'blob:destination-preview') });
    Object.defineProperty(URL, 'revokeObjectURL', { configurable: true, value: vi.fn() });
    mocks.destinationQuery.data = [];
    render(<TourismPackagesPanel />);

    fireEvent.click(screen.getByRole('button', { name: 'New package' }));
    fireEvent.click(screen.getByRole('button', { name: 'Add destination' }));
    fireEvent.change(screen.getByLabelText('Destination name'), { target: { value: 'Kakum National Park' } });
    const image = new File(['image-content'], 'kakum.jpg', { type: 'image/jpeg' });
    fireEvent.change(screen.getByLabelText(/Destination image/), { target: { files: [image] } });
    fireEvent.submit(screen.getByRole('form', { name: 'Add tourism destination' }));

    expect(await screen.findByText('Destination "Kakum National Park" added.')).toBeTruthy();
    expect(mocks.uploadDestinationImage).toHaveBeenCalledWith(image);
    expect(mocks.createDestination).toHaveBeenCalledWith({
      name: 'Kakum National Park',
      countryCode: null,
      description: null,
      imageFileId: 'image-1',
    });
  });

  it('does not offer package creation without the save permission', () => {
    mocks.canAccessAction.mockImplementation((_controller, action) => action !== 'SavePackage');

    render(<TourismPackagesPanel />);

    expect(screen.queryByRole('button', { name: 'New package' })).toBeNull();
  });

  it('shows API save failures and keeps the draft form available', async () => {
    mocks.savePackage.mockRejectedValueOnce(new Error('Package code already exists.'));
    render(<TourismPackagesPanel />);

    fireEvent.click(screen.getByRole('button', { name: 'New package' }));
    fireEvent.change(screen.getByLabelText('Destination'), { target: { value: 'destination-1' } });
    fireEvent.change(screen.getByLabelText('Package name'), { target: { value: 'Coastal Heritage Tour' } });
    fireEvent.change(screen.getByLabelText('Package code'), { target: { value: 'coast-3d' } });
    fireEvent.submit(screen.getByRole('form', { name: 'Create tour package' }));

    expect((await screen.findByRole('alert')).textContent).toContain('Package code already exists.');
    expect(screen.getByRole('form', { name: 'Create tour package' })).toBeTruthy();
  });
});
