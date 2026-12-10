import { cleanup, render, screen, waitFor } from '@testing-library/react';
import { MemoryRouter, Route, Routes } from 'react-router-dom';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { api } from '../../lib/api';
import { OAuthLinkCallbackPage } from './AuthPages';

vi.mock('../../lib/api', () => ({
  api: { post: vi.fn() },
}));

vi.mock('../../hooks/useAuth', () => ({
  useAuth: () => ({ isAuthenticated: true }),
}));

const postApi = vi.mocked(api.post);

beforeEach(() => {
  vi.resetAllMocks();
  postApi.mockResolvedValue(undefined as never);
});

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

describe('OAuthLinkCallbackPage', () => {
  it('sends the Google authorization response to the authenticated link callback', async () => {
    render(
      <MemoryRouter initialEntries={['/auth/link-callback/google?code=auth-code&state=csrf-state']}>
        <Routes>
          <Route path="/auth/link-callback/google" element={<OAuthLinkCallbackPage provider="google" />} />
        </Routes>
      </MemoryRouter>,
    );

    expect((await screen.findByRole('status')).textContent).toContain('Google account connected.');
    await waitFor(() => expect(postApi).toHaveBeenCalledWith(
      '/auth/oauth/google/link/callback',
      { code: 'auth-code', state: 'csrf-state' },
    ));
  });
});
