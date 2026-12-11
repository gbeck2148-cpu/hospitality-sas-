import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { MemoryRouter } from 'react-router-dom';
import { OAuthCallbackPage } from './AuthPages';

const authMocks = vi.hoisted(() => ({
  oauthLogin: vi.fn(),
  verifyMfa: vi.fn(),
}));

vi.mock('../../hooks/useAuth', () => ({
  useAuth: () => ({
    isAuthenticated: false,
    oauthLogin: authMocks.oauthLogin,
    verifyMfa: authMocks.verifyMfa,
  }),
}));

beforeEach(() => {
  vi.resetAllMocks();
  authMocks.oauthLogin.mockResolvedValue({ mfaChallengeToken: 'challenge-token' });
  authMocks.verifyMfa.mockResolvedValue(undefined);
});

afterEach(() => {
  cleanup();
});

function renderMfaPrompt() {
  return render(
    <MemoryRouter initialEntries={['/auth/callback/google?code=oauth-code&state=oauth-state']}>
      <OAuthCallbackPage provider="google" />
    </MemoryRouter>,
  );
}

describe('MFA login prompt', () => {
  it('submits automatically when a six-digit authenticator code is entered', async () => {
    renderMfaPrompt();

    const input = await screen.findByLabelText('Verification code');
    fireEvent.change(input, { target: { value: '123456' } });

    await waitFor(() => {
      expect(authMocks.verifyMfa).toHaveBeenCalledTimes(1);
      expect(authMocks.verifyMfa).toHaveBeenCalledWith('challenge-token', '123456');
    });
  });

  it('keeps backup codes manual-submit', async () => {
    renderMfaPrompt();

    const input = await screen.findByLabelText('Verification code');
    fireEvent.change(input, { target: { value: 'ABCD-1234' } });

    expect(authMocks.verifyMfa).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button', { name: 'Verify' }));

    await waitFor(() => {
      expect(authMocks.verifyMfa).toHaveBeenCalledTimes(1);
      expect(authMocks.verifyMfa).toHaveBeenCalledWith('challenge-token', 'ABCD-1234');
    });
  });
});
