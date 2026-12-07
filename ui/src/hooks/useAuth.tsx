import { createContext, useContext, useState, useCallback, useEffect, type ReactNode } from 'react';
import { api } from '../lib/api';
import { authApi } from '../lib/services';
import type { User } from '../lib/types';

// Returned by /auth/login and /auth/oauth/*/callback when the caller
// has TOTP MFA enrolled — password (or the OAuth identity) was
// correct, but the login isn't complete yet. The frontend must
// collect a code and call verifyMfa() with the challenge token below.
export interface MfaChallenge {
  mfaChallengeToken: string;
}

interface AuthState {
  user: User | null;
  isReady: boolean;
  isAuthenticated: boolean;
  profilePhotoUrl: string | null;
  profileLoading: boolean;
  profileError: string | null;
  uploadProfilePhoto: (file: File) => Promise<void>;
  // Resolves to an MfaChallenge when the account has MFA enrolled
  // (caller should render the MFA code prompt); resolves to undefined
  // when login completed immediately (no MFA enrolled).
  login: (email: string, password: string, subdomain: string) => Promise<MfaChallenge | undefined>;
  // Completes an MFA-gated login — pass the token from the MfaChallenge
  // above and the 6-digit code (or an XXXX-XXXX backup code).
  verifyMfa: (challengeToken: string, code: string) => Promise<void>;
  oauthLogin: (provider: 'google' | 'apple', code: string, state: string, subdomain: string) => Promise<MfaChallenge | undefined>;
  logout: () => Promise<void>;
}

const AuthContext = createContext<AuthState | null>(null);

export function AuthProvider({ children }: { children: ReactNode }) {
  const [isReady, setIsReady] = useState(false);
  const [isAuthenticated, setIsAuthenticated] = useState(false);
  const [profilePhotoUrl, setProfilePhotoUrl] = useState<string | null>(null);
  const [profileLoading, setProfileLoading] = useState(false);
  const [profileError, setProfileError] = useState<string | null>(null);
  const [user, setUser] = useState<User | null>(null);

  const loadCurrentUser = useCallback(async () => {
    const profile = await authApi.me();
    const currentUser: User = {
      email: profile.email,
      role: profile.role,
      jobRoles: profile.jobRoles,
      tenantId: profile.tenantId,
      staffMemberId: profile.staffMemberId,
    };
    setUser(currentUser);
    setIsAuthenticated(true);
    setProfilePhotoUrl(profile.profilePhotoUrl);
    setProfileError(null);
  }, []);

  useEffect(() => {
    let active = true;
    api.clearLegacyTenantToken();
    setProfileLoading(true);

    void authApi.me()
      .then(profile => {
        if (!active) return;
        setUser({
          email: profile.email,
          role: profile.role,
          jobRoles: profile.jobRoles,
          tenantId: profile.tenantId,
          staffMemberId: profile.staffMemberId,
        });
        setIsAuthenticated(true);
        setProfilePhotoUrl(profile.profilePhotoUrl);
      })
      .catch(error => {
        if (!active) return;
        setUser(null);
        setIsAuthenticated(false);
        setProfilePhotoUrl(null);
        if (!(error instanceof Error && error.message === 'Session expired. Please log in again.')) {
          setProfileError(error instanceof Error ? error.message : 'Failed to restore your session.');
        }
      })
      .finally(() => {
        if (active) {
          setProfileLoading(false);
          setIsReady(true);
        }
      });

    return () => { active = false; };
  }, []);

  const uploadProfilePhoto = useCallback(async (file: File) => {
    const result = await authApi.uploadProfilePhoto(file);
    setProfilePhotoUrl(result.profilePhotoUrl);
    setProfileError(null);
  }, []);

  // Auto-logout when API detects a 401 response
  useEffect(() => {
    api.setOnTokenExpired(() => {
      setUser(null);
      setIsAuthenticated(false);
      setProfilePhotoUrl(null);
    }, 'tenant');
    return () => api.setOnTokenExpired(null, 'tenant');
  }, []);

  const login = useCallback(async (email: string, password: string, subdomain: string) => {
    const res = await api.post<{ expiresAt?: string; mfaRequired?: boolean; mfaChallengeToken?: string }>(
      '/auth/login', { email, password, subdomain }
    );
    if (res.mfaRequired && res.mfaChallengeToken) {
      // Password was correct but MFA hasn't been satisfied yet — don't
      // set a token, hand the challenge back so the caller can render
      // the code-entry prompt and call verifyMfa() next.
      return { mfaChallengeToken: res.mfaChallengeToken };
    }
    await loadCurrentUser();
    return undefined;
  }, [loadCurrentUser]);

  const verifyMfa = useCallback(async (challengeToken: string, code: string) => {
    await api.post<{ expiresAt: string }>('/auth/mfa/verify-login', {
      challengeToken, code,
    });
    await loadCurrentUser();
  }, [loadCurrentUser]);

  // "Sign in with Google/Apple" — step 2 (the callback). Step 1
  // (redirecting the browser to the provider) is a plain window
  // navigation, not part of this hook — see AuthPages.tsx's
  // OAuthButtons component.
  const oauthLogin = useCallback(async (provider: 'google' | 'apple', code: string, state: string, subdomain: string) => {
    const res = await api.post<{ expiresAt?: string; mfaRequired?: boolean; mfaChallengeToken?: string }>(
      `/auth/oauth/${provider}/callback`, { code, state, subdomain }
    );
    if (res.mfaRequired && res.mfaChallengeToken) {
      return { mfaChallengeToken: res.mfaChallengeToken };
    }
    await loadCurrentUser();
    return undefined;
  }, [loadCurrentUser]);

  const logout = useCallback(async () => {
    setUser(null);
    setIsAuthenticated(false);
    setProfilePhotoUrl(null);
    await api.post<void>('/auth/logout', {});
  }, []);

  return (
    <AuthContext.Provider value={{
      user, isReady, isAuthenticated, profilePhotoUrl, profileLoading, profileError,
      uploadProfilePhoto, login, verifyMfa, oauthLogin, logout,
    }}>
      {children}
    </AuthContext.Provider>
  );
}

export function useAuth() {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error('useAuth must be used within AuthProvider');
  return ctx;
}
