import { useState } from 'react';
import { Outlet } from 'react-router-dom';
import { Sidebar, Header } from './Sidebar';
import { EntitlementsProvider, useEntitlements } from '../../hooks/useEntitlements';
import { MyPermissionsProvider, useMyPermissions } from '../../hooks/useMyPermissions';

export function AppLayout() {
  const [sidebarOpen, setSidebarOpen] = useState(false);

  return (
    <EntitlementsProvider>
      <MyPermissionsProvider>
        <div className="flex h-dvh overflow-hidden bg-gray-50">
          <a className="skip-link" href="#main-content">Skip to main content</a>
          <Sidebar open={sidebarOpen} onClose={() => setSidebarOpen(false)} />
          <div className="flex-1 flex flex-col overflow-hidden">
            <Header menuOpen={sidebarOpen} onMenuToggle={() => setSidebarOpen(true)} />
            <EntitlementLoadError />
            <PermissionLoadError />
            <main id="main-content" tabIndex={-1} className="app-main min-h-0 min-w-0 flex-1 overflow-y-auto px-4 py-5 sm:px-6 lg:px-8 lg:py-7">
              <Outlet />
            </main>
          </div>
        </div>
      </MyPermissionsProvider>
    </EntitlementsProvider>
  );
}

function EntitlementLoadError() {
  const { error, refresh } = useEntitlements();
  if (!error) return null;

  return (
    <div role="alert" className="flex flex-wrap items-center justify-between gap-3 border-b border-amber-200 bg-amber-50 px-4 py-2 text-sm text-amber-900">
      <span>Subscription entitlements could not be loaded. Service navigation is hidden until access can be verified.</span>
      <button type="button" onClick={() => void refresh()} className="min-h-11 rounded-lg px-3 font-semibold underline underline-offset-2">Retry</button>
    </div>
  );
}

function PermissionLoadError() {
  const { error, refresh } = useMyPermissions();
  if (!error) return null;

  return (
    <div role="alert" className="flex flex-wrap items-center justify-between gap-3 border-b border-amber-200 bg-amber-50 px-4 py-2 text-sm text-amber-900">
      <span>Workspace permissions could not be verified. Navigation and workspaces are hidden until access can be checked.</span>
      <button type="button" onClick={refresh} className="min-h-11 rounded-lg px-3 font-semibold underline underline-offset-2">
        Retry
      </button>
    </div>
  );
}
