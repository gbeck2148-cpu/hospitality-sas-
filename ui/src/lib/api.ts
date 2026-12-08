const API_BASE = '/api/v1';

type TokenExpiredCallback = () => void;
type AuthTokenType = 'tenant' | 'platformAdmin' | 'rider';

function isPagedResult(value: unknown): value is {
  items: unknown[];
  page: number;
  pageSize: number;
  totalCount: number;
} {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  const result = value as Record<string, unknown>;
  return Array.isArray(result.items)
    && typeof result.page === 'number'
    && typeof result.pageSize === 'number'
    && typeof result.totalCount === 'number';
}

class ApiClient {
  private readonly onTokenExpired: Partial<Record<AuthTokenType, TokenExpiredCallback>> = {};
  private tenantCsrfToken: string | null = null;
  private tenantCsrfRequest: Promise<string> | null = null;
  private platformAdminCsrfToken: string | null = null;
  private platformAdminCsrfRequest: Promise<string> | null = null;
  private tenantRefreshRequest: Promise<boolean> | null = null;

  clearLegacyTenantToken() {
    localStorage.removeItem('auth_token');
  }

  setRiderToken(token: string | null) {
    if (token) localStorage.setItem('rider_token', token);
    else localStorage.removeItem('rider_token');
  }

  getToken(type: AuthTokenType = 'tenant'): string | null {
    return type === 'rider' ? localStorage.getItem('rider_token') : null;
  }

  setOnTokenExpired(cb: TokenExpiredCallback | null, type: AuthTokenType = 'tenant') {
    if (cb) this.onTokenExpired[type] = cb;
    else delete this.onTokenExpired[type];
  }

  private getAuthTokenType(path: string): AuthTokenType {
    if (path.startsWith('/platform-admin/')) return 'platformAdmin';
    return path.startsWith('/riders/') ? 'rider' : 'tenant';
  }

  private isPublicAuthRequest(path: string): boolean {
    if (/^\/auth\/oauth\/[^/]+\/(?:authorize-url|callback)$/.test(path)) {
      return true;
    }

    return [
      '/platform-admin/auth/bootstrap',
      '/platform-admin/auth/csrf',
      '/platform-admin/auth/login',
      '/platform-admin/auth/logout',
      '/riders/tenants',
      '/riders/register',
      '/riders/login',
      '/auth/login',
      '/auth/refresh',
      '/auth/logout',
      '/auth/forgot-password',
      '/auth/reset-password',
      '/auth/verify-email',
      '/auth/resend-verification',
      '/auth/mfa/verify-login',
    ].some((route) => path.startsWith(route));
  }

  private getTenantHeader(path: string): Record<string, string> {
    const subdomain = localStorage.getItem('tenant_subdomain');
    return subdomain && !path.startsWith('/platform-admin/') && !path.startsWith('/riders/')
      ? { 'X-Tenant-ID': subdomain }
      : {};
  }

  private async ensureTenantCsrfToken(): Promise<string> {
    if (this.tenantCsrfToken) return this.tenantCsrfToken;
    if (!this.tenantCsrfRequest) {
      this.tenantCsrfRequest = (async () => {
        const response = await this.fetchRaw(`${API_BASE}/auth/csrf`, {
          headers: this.getTenantHeader('/auth/csrf'),
        });
        if (!response.ok) throw new Error(`Could not initialize tenant CSRF protection (HTTP ${response.status}).`);
        const payload: unknown = await response.json();
        if (!payload || typeof payload !== 'object' || typeof (payload as Record<string, unknown>).csrfToken !== 'string') {
          throw new Error('Tenant CSRF endpoint returned an invalid response.');
        }
        this.tenantCsrfToken = (payload as { csrfToken: string }).csrfToken;
        return this.tenantCsrfToken;
      })().finally(() => {
        this.tenantCsrfRequest = null;
      });
    }
    return this.tenantCsrfRequest;
  }

  private async ensurePlatformAdminCsrfToken(): Promise<string> {
    if (this.platformAdminCsrfToken) return this.platformAdminCsrfToken;
    if (!this.platformAdminCsrfRequest) {
      this.platformAdminCsrfRequest = (async () => {
        const response = await this.fetchRaw(`${API_BASE}/platform-admin/auth/csrf`);
        if (!response.ok) throw new Error(`Could not initialize platform-admin CSRF protection (HTTP ${response.status}).`);
        const payload: unknown = await response.json();
        if (!payload || typeof payload !== 'object' || typeof (payload as Record<string, unknown>).csrfToken !== 'string') {
          throw new Error('Platform-admin CSRF endpoint returned an invalid response.');
        }
        this.platformAdminCsrfToken = (payload as { csrfToken: string }).csrfToken;
        return this.platformAdminCsrfToken;
      })().finally(() => {
        this.platformAdminCsrfRequest = null;
      });
    }
    return this.platformAdminCsrfRequest;
  }

  async initializePlatformAdminCsrf(): Promise<void> {
    await this.ensurePlatformAdminCsrfToken();
  }

  private async refreshTenantSession(): Promise<boolean> {
    if (!this.tenantRefreshRequest) {
      if (typeof navigator === 'undefined' || !navigator.locks) return false;
      this.tenantRefreshRequest = navigator.locks.request('hospitality-saas-tenant-refresh', async () => {
        const csrfToken = await this.ensureTenantCsrfToken();
        const response = await this.fetchRaw(`${API_BASE}/auth/refresh`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            ...this.getTenantHeader('/auth/refresh'),
            'X-Tenant-Auth': 'cookie',
            'X-Tenant-CSRF': csrfToken,
          },
          body: '{}',
        });
        if (response.status === 401) return false;
        if (!response.ok) {
          const error: unknown = await response.json().catch(() => null);
          if (error && typeof error === 'object' && typeof (error as Record<string, unknown>).error === 'string') {
            throw new Error((error as { error: string }).error);
          }
          throw new Error(`Could not refresh tenant session (HTTP ${response.status}).`);
        }
        return true;
      }).finally(() => {
        this.tenantRefreshRequest = null;
      });
    }
    return this.tenantRefreshRequest;
  }

  async fetchRaw(input: RequestInfo | URL, options: RequestInit = {}): Promise<Response> {
    const target = typeof input === 'string' || input instanceof URL ? input.toString() : input.url;
    const url = new URL(target, window.location.origin);
    const isPlatformAdminRequest = url.origin === window.location.origin
      && url.pathname.startsWith(`${API_BASE}/platform-admin/`);
    const headers = new Headers(options.headers);

    if (isPlatformAdminRequest) {
      headers.delete('Authorization');
      const method = (options.method ?? 'GET').toUpperCase();
      if (!['GET', 'HEAD', 'OPTIONS'].includes(method)) {
        headers.set('X-PlatformAdmin-CSRF', await this.ensurePlatformAdminCsrfToken());
      }
    }

    const response = await fetch(input, {
      ...options,
      headers,
      credentials: options.credentials ?? 'same-origin',
    });
    if (isPlatformAdminRequest && response.status === 401) {
      const path = url.pathname.slice(API_BASE.length);
      if (!this.isPublicAuthRequest(path))
        this.onTokenExpired.platformAdmin?.();
    }
    return response;
  }

  private async request<T>(
    path: string,
    options: RequestInit = {},
    preservePagedResult = false,
  ): Promise<T> {
    const tokenType = this.getAuthTokenType(path);
    const publicAuthRequest = this.isPublicAuthRequest(path);
    const isFormData = typeof FormData !== 'undefined' && options.body instanceof FormData;
    const headers: Record<string, string> = {
      ...(!isFormData ? { 'Content-Type': 'application/json' } : {}),
      ...this.getTenantHeader(path),
      ...(options.headers as Record<string, string>),
    };

    if (tokenType === 'tenant') {
      headers['X-Tenant-Auth'] = 'cookie';
      const method = (options.method ?? 'GET').toUpperCase();
      if (!['GET', 'HEAD', 'OPTIONS'].includes(method))
        headers['X-Tenant-CSRF'] = await this.ensureTenantCsrfToken();
    }

    const token = publicAuthRequest || tokenType === 'platformAdmin' || tokenType === 'tenant'
      ? null
      : this.getToken(tokenType);
    if (token) {
      headers['Authorization'] = `Bearer ${token}`;
    }

    const requestOptions: RequestInit = {
      ...options,
      headers,
    };
    let response = await this.fetchRaw(`${API_BASE}${path}`, requestOptions);
    if (response.status === 401
      && !publicAuthRequest
      && tokenType === 'tenant'
      && response.headers.get('WWW-Authenticate')?.includes('Bearer')
      && await this.refreshTenantSession()) {
      response = await this.fetchRaw(`${API_BASE}${path}`, requestOptions);
    }

    // Auto-logout on 401 (token expired or invalid)
    if (response.status === 401 && !publicAuthRequest) {
      if (tokenType === 'rider') {
        this.setRiderToken(null);
        this.onTokenExpired[tokenType]?.();
      } else if (tokenType === 'tenant') {
        this.clearLegacyTenantToken();
        this.onTokenExpired[tokenType]?.();
      }
      throw new Error('Session expired. Please log in again.');
    }

    if (!response.ok) {
      const error: unknown = await response.json().catch(() => ({ message: response.statusText }));
      if (error && typeof error === 'object') {
        const payload = error as Record<string, unknown>;
        if (payload.code === 'module_entitlement_required' && typeof payload.moduleKey === 'string') {
          throw new Error(`Module not included in your subscription [${payload.moduleKey}]`);
        }
        if (typeof payload.error === 'string') throw new Error(payload.error);
        if (typeof payload.message === 'string') throw new Error(payload.message);
      }
      throw new Error(`HTTP ${response.status}`);
    }

    if (response.status === 204) return undefined as T;
    // Some endpoints return empty body on 200 (e.g. finalize, mark-paid)
    const text = await response.text();
    if (!text) return undefined as T;
    const payload: unknown = JSON.parse(text);
    return (isPagedResult(payload) && !preservePagedResult ? payload.items : payload) as T;
  }

  get<T>(path: string, params?: Record<string, string>) {
    const qs = params ? '?' + new URLSearchParams(params).toString() : '';
    return this.request<T>(`${path}${qs}`);
  }

  getPaged<T>(path: string, params?: Record<string, string>) {
    const qs = params ? '?' + new URLSearchParams(params).toString() : '';
    return this.request<T>(`${path}${qs}`, {}, true);
  }

  async getBlob(path: string): Promise<Blob> {
    const tokenType = this.getAuthTokenType(path);
    const headers: Record<string, string> = this.getTenantHeader(path);
    if (tokenType === 'tenant') headers['X-Tenant-Auth'] = 'cookie';
    const token = tokenType === 'platformAdmin' || tokenType === 'tenant' ? null : this.getToken(tokenType);
    if (token) headers.Authorization = `Bearer ${token}`;
    const requestOptions: RequestInit = { headers };
    let response = await this.fetchRaw(`${API_BASE}${path}`, requestOptions);
    if (response.status === 401
      && tokenType === 'tenant'
      && response.headers.get('WWW-Authenticate')?.includes('Bearer')
      && await this.refreshTenantSession()) {
      response = await this.fetchRaw(`${API_BASE}${path}`, requestOptions);
    }
    if (response.status === 401) {
      if (tokenType !== 'platformAdmin') {
        if (tokenType === 'tenant') this.clearLegacyTenantToken();
        this.onTokenExpired[tokenType]?.();
      }
      throw new Error('Session expired. Please log in again.');
    }
    if (!response.ok) {
      const error = await response.json().catch(() => ({ message: response.statusText }));
      throw new Error(error.error || error.message || `HTTP ${response.status}`);
    }
    return response.blob();
  }

  post<T>(path: string, body?: unknown) {
    return this.request<T>(path, {
      method: 'POST',
      body: body ? JSON.stringify(body) : undefined,
    });
  }

  postWithHeaders<T>(path: string, body: unknown, headers: Record<string, string>) {
    return this.request<T>(path, {
      method: 'POST',
      headers,
      body: body ? JSON.stringify(body) : undefined,
    });
  }

  postFormData<T>(path: string, body: FormData) {
    return this.request<T>(path, {
      method: 'POST',
      body,
    });
  }

  postUnauthenticated<T>(path: string, body?: unknown) {
    const headers = { 'Content-Type': 'application/json' };
    return this.fetchRaw(`${API_BASE}${path}`, {
      method: 'POST',
      headers,
      body: body ? JSON.stringify(body) : undefined,
    }).then(async (response) => {
      const payload = await response.json().catch(() => ({ message: response.statusText }));
      if (!response.ok) {
        throw new Error(payload.error || payload.message || `HTTP ${response.status}`);
      }
      return payload as T;
    });
  }

  put<T>(path: string, body?: unknown) {
    return this.request<T>(path, {
      method: 'PUT',
      body: body ? JSON.stringify(body) : undefined,
    });
  }

  patch<T>(path: string, body?: unknown) {
    return this.request<T>(path, {
      method: 'PATCH',
      body: body ? JSON.stringify(body) : undefined,
    });
  }

  delete<T>(path: string) {
    return this.request<T>(path, { method: 'DELETE' });
  }
}

export const api = new ApiClient();
