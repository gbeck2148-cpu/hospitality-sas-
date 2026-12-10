import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { api } from '../../lib/api';
import { PlatformStorefrontChannelsPanel } from './PlatformStorefrontChannelsPanel';

vi.mock('../../lib/api', () => ({
  api: { get: vi.fn(), put: vi.fn() },
}));

const settings = {
  values: {
    'WhatsApp:ApiVersion': 'v25.0',
    'StorefrontChannels:Providers:jumia:Enabled': 'false',
    'StorefrontChannels:Providers:jumia:BaseUrl': 'https://vendor-api.jumia.com',
    'StorefrontChannels:Providers:jumia:CreatePath': 'feeds/products/create',
    'StorefrontChannels:Providers:jumia:UpdatePath': 'feeds/products/update',
    'StorefrontChannels:Providers:jumia:DeletePath': 'feeds/products/status',
    'StorefrontChannels:Providers:jumia:TokenPath': '/token',
    'StorefrontChannels:Providers:bolt_food:Enabled': 'false',
    'StorefrontChannels:Providers:bolt_food:BaseUrl': 'https://node.bolt.eu/delivery-provider-pos',
    'StorefrontChannels:Providers:bolt_food:CreatePath': 'pim/v1/products/import/create',
    'StorefrontChannels:Providers:bolt_food:UpdatePath': 'pim/v1/products/import/edit',
    'StorefrontChannels:Providers:bolt_food:DeletePath': 'pim/v1/products/delist',
    'StorefrontChannels:UberEats:ClientId': '',
    'StorefrontChannels:UberEats:RedirectUri': '',
    'StorefrontChannels:UberEats:FrontendUrl': '',
    'StorefrontChannels:UberEats:ApiBaseUrl': 'https://api.uber.com',
    'StorefrontChannels:UberEats:AuthBaseUrl': 'https://auth.uber.com',
    'StorefrontChannels:UberEats:Scopes': 'eats.store eats.order',
    'Oauth:Google:ClientId': 'google-client-id',
  },
  configuredSecrets: ['StorefrontChannels:UberEats:ClientSecret', 'Oauth:Google:ClientSecret'],
  storedSecrets: ['StorefrontChannels:UberEats:ClientSecret', 'Oauth:Google:ClientSecret'],
  providerReady: { whatsapp: false, jumia: false, bolt_food: false, uber_eats: false, google_oauth: true },
  updatedAt: null,
};

const getSettings = vi.mocked(api.get);
const saveSettings = vi.mocked(api.put);

beforeEach(() => {
  vi.resetAllMocks();
  getSettings.mockResolvedValue(settings);
  saveSettings.mockResolvedValue(settings);
});

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

describe('PlatformStorefrontChannelsPanel', () => {
  it('keeps the shared Uber app secret write-only', async () => {
    render(<PlatformStorefrontChannelsPanel />);

    const secretInput = await screen.findByLabelText('OAuth client secret') as HTMLInputElement;
    expect(secretInput.value).toBe('');
    expect(secretInput.parentElement?.textContent).toContain('A secret is configured; it is hidden.');

    fireEvent.change(secretInput, { target: { value: 'replacement-app-secret' } });
    fireEvent.click(screen.getByRole('button', { name: 'Save shared settings' }));

    await waitFor(() => expect(saveSettings).toHaveBeenCalled());
    expect(saveSettings).toHaveBeenCalledWith(
      '/platform-admin/integrations/storefront-channels',
      expect.objectContaining({
        values: expect.objectContaining({ 'StorefrontChannels:UberEats:ClientSecret': 'replacement-app-secret' }),
        clearSecrets: [],
      }),
    );
  });

  it('lets platform admins configure Google OAuth without returning the saved secret', async () => {
    render(<PlatformStorefrontChannelsPanel />);

    const secretInput = await screen.findByLabelText('Google OAuth client secret') as HTMLInputElement;
    expect(secretInput.value).toBe('');
    expect(screen.getByText('Ready')).toBeTruthy();

    fireEvent.change(secretInput, { target: { value: 'replacement-google-secret' } });
    fireEvent.click(screen.getByRole('button', { name: 'Save shared settings' }));

    await waitFor(() => expect(saveSettings).toHaveBeenCalled());
    expect(saveSettings).toHaveBeenCalledWith(
      '/platform-admin/integrations/storefront-channels',
      expect.objectContaining({
        values: expect.objectContaining({
          'Oauth:Google:ClientId': 'google-client-id',
          'Oauth:Google:ClientSecret': 'replacement-google-secret',
        }),
        clearSecrets: [],
      }),
    );
    expect(screen.getByText(/Google sign-in/)).toBeTruthy();
  });

  it('keeps tenant account details out of shared endpoint settings', async () => {
    render(<PlatformStorefrontChannelsPanel />);

    expect(await screen.findAllByLabelText('HTTPS base URL')).toHaveLength(2);
    expect(screen.getByText('Jumia Eats')).toBeTruthy();
    expect(screen.getByText('Bolt Food')).toBeTruthy();
    expect(screen.getAllByLabelText('Enable this provider for tenant connections')).toHaveLength(2);
    expect(screen.queryByLabelText('Meta app secret')).toBeNull();
    expect(screen.queryByLabelText('Jumia brand code')).toBeNull();
    expect(screen.queryByLabelText('Jumia business client codes (comma-separated)')).toBeNull();
  });
});
