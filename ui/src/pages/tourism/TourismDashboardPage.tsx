import { Compass, CalendarDays, CircleDollarSign, Clock3, UsersRound } from 'lucide-react';
import { ErrorBanner, LoadingSpinner } from '../../components/shared';
import { useAuth } from '../../hooks/useAuth';
import { useApi } from '../../hooks/useApi';
import { tourismApi } from '../../lib/services';
import { TourismPackagesPanel } from './TourismPackagesPanel';
import { TourismFleetPanel } from './TourismFleetPanel';
import { TourismPartnersPanel } from './TourismPartnersPanel';

const roleTitles: Record<string, string> = {
  TourismReservationsAgent: 'Reservations workspace',
  TourismSalesManager: 'Tourism sales',
  TourismProductDesigner: 'Tour products',
  TourismProcurementOfficer: 'Supplier and allotment desk',
  TourismOperationsCoordinator: 'Departure operations',
  TourismCustomerService: 'Traveler service',
  TourismFleetManager: 'Tour fleet',
};

const roleDescriptions: Record<string, string> = {
  TourismReservationsAgent: 'Work enquiries, quotes, traveler capture, deposits and confirmations.',
  TourismSalesManager: 'Review pipeline, approvals, partner terms and low-fill departures.',
  TourismProductDesigner: 'Maintain published packages, season pricing and itineraries.',
  TourismProcurementOfficer: 'Track contracts, allotments and supplier confirmations.',
  TourismOperationsCoordinator: 'Coordinate assigned resources, manifests, incidents and departures.',
  TourismCustomerService: 'Resolve traveler requests, amendments and communications.',
  TourismFleetManager: 'Manage vehicle availability, assignments and document readiness.',
};

const metrics = [
  { key: 'openLeads', label: 'Open enquiries', icon: UsersRound },
  { key: 'pendingQuotes', label: 'Pending quotes', icon: CircleDollarSign },
  { key: 'expiringQuotes', label: 'Quotes expiring soon', icon: Clock3 },
  { key: 'upcomingDepartures', label: 'Departures in 30 days', icon: CalendarDays },
  { key: 'lowFillDepartures', label: 'Low-fill departures', icon: Compass },
] as const;

export function TourismDashboardPage() {
  const { user } = useAuth();
  const { data, loading, error, refresh } = useApi(tourismApi.dashboard, []);
  const title = user?.jobRoles
    .map(role => roleTitles[role])
    .find((value): value is string => value !== undefined) ?? 'Tourism overview';
  const roleKey = user?.jobRoles.find(role => roleTitles[role] !== undefined);
  const description = roleKey ? roleDescriptions[roleKey] : 'Sales pipeline and upcoming departure readiness.';

  return (
    <main className="space-y-6">
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <p className="text-sm font-semibold uppercase tracking-wide text-brand-700">Tourism ERP</p>
          <h1 className="mt-1 text-2xl font-bold text-gray-950">{title}</h1>
          <p className="mt-1 text-sm text-gray-600">{description}</p>
        </div>
        <button type="button" className="control-button-secondary" onClick={() => void refresh()}>
          Refresh
        </button>
      </header>

      {error && <ErrorBanner error={error} onRetry={() => void refresh()} />}
      {loading && <LoadingSpinner />}
      {data && (
        <section aria-label="Tourism overview metrics" className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
          {metrics.map(({ key, label, icon: Icon }) => (
            <article key={key} className="card flex items-center gap-4 p-5">
              <span className="flex h-11 w-11 items-center justify-center rounded-xl bg-brand-50 text-brand-700">
                <Icon size={20} aria-hidden="true" />
              </span>
              <div>
                <p className="text-sm text-gray-600">{label}</p>
                <p className="mt-1 text-2xl font-semibold text-gray-950">{data[key]}</p>
              </div>
            </article>
          ))}
        </section>
      )}

      <TourismPackagesPanel />
      <TourismPartnersPanel />
      <TourismFleetPanel />
    </main>
  );
}
