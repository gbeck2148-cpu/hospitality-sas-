import { cleanup, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { api } from '../../lib/api';
import { SecuritySettingsPage } from './SecuritySettingsPage';

vi.mock('../../lib/api', () => ({
  api: { get: vi.fn(), post: vi.fn(), delete: vi.fn() },
}));

const getApi = vi.mocked(api.get);

beforeEach(() => {
  vi.resetAllMocks();
  getApi.mockImplementation((path: string) => {
    if (path === '/auth/mfa/status') {
      return Promise.resolve({
        isEnabled: false,
        method: null,
        verifiedAt: null,
        remainingBackupCodes: 0,
      }) as never;
    }

    return Promise.resolve([]) as never;
  });
});

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

describe('SecuritySettingsPage Google account linking', () => {
  it('offers Google connection when no Google account is linked', async () => {
    render(<SecuritySettingsPage />);

    expect(await screen.findByRole('button', { name: 'Connect Google' })).toBeTruthy();
  });

  it('shows a linked Google account as locked and does not offer unlinking', async () => {
    getApi.mockImplementation((path: string) => {
      if (path === '/auth/mfa/status') {
        return Promise.resolve({
          isEnabled: false,
          method: null,
          verifiedAt: null,
          remainingBackupCodes: 0,
        }) as never;
      }

      return Promise.resolve([{
        id: 'linked-google-account',
        provider: 'Google',
        email: 'staff@example.com',
        linkedAt: '2026-12-01T00:00:00Z',
        lastLoginAt: null,
      }]) as never;
    });

    render(<SecuritySettingsPage />);

    expect(await screen.findByText('Cannot be changed')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Connect Google' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Unlink' })).toBeNull();
    await waitFor(() => expect(getApi).toHaveBeenCalledWith('/auth/oauth/accounts'));
  });
});
