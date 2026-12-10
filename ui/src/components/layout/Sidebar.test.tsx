import { cleanup, render, screen } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Sidebar } from './Sidebar';

const mocks = vi.hoisted(() => ({
  hasModule: vi.fn((_moduleKey?: string | null) => true),
  canAccessController: vi.fn((_controllers: string | readonly string[]) => true),
  canAccessAction: vi.fn((_controller: string, _action: string, _httpMethod?: string) => true),
}));

vi.mock('../../hooks/useAuth', () => ({
  useAuth: () => ({
    user: { email: 'owner@example.test', role: 'Owner' },
    logout: vi.fn(),
  }),
}));

vi.mock('../../hooks/useEntitlements', () => ({
  useEntitlements: () => ({ loading: false, hasModule: mocks.hasModule }),
}));

vi.mock('../../hooks/useMyPermissions', () => ({
  useMyPermissions: () => ({
    loading: false,
    error: null,
    canAccessController: mocks.canAccessController,
    canAccessAction: mocks.canAccessAction,
  }),
}));

vi.mock('../../hooks/useIsCompactNavigation', () => ({
  useIsCompactNavigation: () => false,
}));

function renderSidebar() {
  return render(
    <MemoryRouter>
      <Sidebar open onClose={() => {}} />
    </MemoryRouter>,
  );
}

describe('tenant sidebar', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.hasModule.mockImplementation(() => true);
    mocks.canAccessController.mockImplementation(() => true);
    mocks.canAccessAction.mockImplementation(() => true);
  });

  afterEach(cleanup);

  it('shows Tourism in the grouped workspace navigation when access is available', () => {
    renderSidebar();

    expect(screen.getByRole('link', { name: /^Tourism$/ }).getAttribute('href')).toBe('/tourism');
    expect(screen.getByRole('link', { name: 'Tourism Partners' }).getAttribute('href')).toBe('/tourism-partner');
    expect(screen.getByRole('region', { name: 'Operations' })).toBeTruthy();
    expect(screen.getByRole('region', { name: 'Administration' })).toBeTruthy();
  });

  it('keeps Tourism hidden when its module is not entitled', () => {
    mocks.hasModule.mockImplementation(moduleKey => moduleKey !== 'tourism_erp');

    renderSidebar();

    expect(screen.queryByRole('link', { name: /^Tourism$/ })).toBeNull();
    expect(screen.queryByRole('link', { name: 'Tourism Partners' })).toBeNull();
  });

  it('requires Tourism dashboard permission without hiding other permitted tourism links', () => {
    mocks.canAccessAction.mockReturnValue(false);

    renderSidebar();

    expect(screen.queryByRole('link', { name: /^Tourism$/ })).toBeNull();
    expect(screen.getByRole('link', { name: 'Tourism Partners' })).toBeTruthy();
  });
});
