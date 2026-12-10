import { useState } from 'react';
import { CalendarDays, FileText, ReceiptText, UsersRound } from 'lucide-react';
import { ErrorBanner, LoadingSpinner } from '../../components/shared';
import { useApi } from '../../hooks/useApi';
import { tourismPartnerApi } from '../../lib/services';

type PartnerTab = 'availability' | 'bookings' | 'vouchers' | 'statements';

export function TourismPartnerPage() {
  const [tab, setTab] = useState<PartnerTab>('availability');
  const availability = useApi(tourismPartnerApi.availability, []);
  const bookings = useApi(tourismPartnerApi.bookings, []);
  const vouchers = useApi(tourismPartnerApi.vouchers, []);
  const statements = useApi(tourismPartnerApi.statements, []);
  const active = tab === 'availability'
    ? availability
    : tab === 'bookings'
      ? bookings
      : tab === 'vouchers'
        ? vouchers
        : statements;

  return (
    <main className="space-y-6">
      <header>
        <h1 className="text-2xl font-bold text-gray-950">Tourism partner portal</h1>
        <p className="mt-1 text-sm text-gray-600">Departures, own bookings, vouchers and commission statements.</p>
      </header>

      <nav aria-label="Partner sections" className="flex flex-wrap gap-2 border-b border-gray-200">
        {([
          ['availability', 'Availability', CalendarDays],
          ['bookings', 'My bookings', UsersRound],
          ['vouchers', 'Vouchers', ReceiptText],
          ['statements', 'Commissions', FileText],
        ] as const).map(([key, label, Icon]) => (
          <button
            key={key}
            type="button"
            className={tab === key ? 'border-b-2 border-brand-600 px-3 py-3 text-sm font-semibold text-brand-700' : 'px-3 py-3 text-sm text-gray-600'}
            onClick={() => setTab(key)}
          >
            <span className="flex items-center gap-2"><Icon size={16} aria-hidden="true" />{label}</span>
          </button>
        ))}
      </nav>

      {active.error?.includes('No active tourism partner account is linked') ? (
        <section role="alert" className="rounded-lg border border-amber-200 bg-amber-50 p-4 text-sm text-amber-950">
          <h2 className="font-semibold">Your tourism partner account is not linked yet</h2>
          <p className="mt-1">Ask your workspace Owner, Manager, or Tourism Sales Manager to open Tourism → Tourism partners and link your login to the correct partner.</p>
          <button type="button" className="mt-2 font-medium underline" onClick={() => void active.refresh()}>Try again</button>
        </section>
      ) : active.error && <ErrorBanner error={active.error} onRetry={() => void active.refresh()} />}
      {active.loading && <LoadingSpinner />}
      {tab === 'availability' && availability.data && (
        availability.data.length === 0
          ? <p className="text-sm text-gray-600">No open departures are currently available.</p>
          : <div className="grid gap-3 lg:grid-cols-2">
              {availability.data.map(departure => (
                <article key={departure.departureId} className="card p-5">
                  <p className="text-xs font-semibold uppercase tracking-wide text-brand-700">{departure.packageCode}</p>
                  <h2 className="mt-1 font-semibold text-gray-950">{departure.packageName}</h2>
                  <p className="mt-1 text-sm text-gray-600">{departure.destinationName} · {departure.startsOn} to {departure.endsOn}</p>
                  <p className="mt-3 text-sm"><strong>{departure.remainingCapacity}</strong> places remaining</p>
                  {departure.netRatePerTraveler !== null && (
                    <p className="mt-1 text-sm text-gray-600">Net rate: {departure.currencyCode} {departure.netRatePerTraveler}</p>
                  )}
                </article>
              ))}
            </div>
      )}
      {tab === 'bookings' && bookings.data && (
        bookings.data.length === 0
          ? <p className="text-sm text-gray-600">No partner bookings yet.</p>
          : <div className="overflow-x-auto"><table className="min-w-full text-left text-sm">
              <thead><tr className="border-b text-gray-600"><th className="px-3 py-2">Reference</th><th className="px-3 py-2">Package</th><th className="px-3 py-2">Travelers</th><th className="px-3 py-2">Status</th><th className="px-3 py-2">Balance</th></tr></thead>
              <tbody>{bookings.data.map(booking => (
                <tr key={booking.id} className="border-b border-gray-100">
                  <td className="px-3 py-3 font-medium">{booking.bookingReference}</td>
                  <td className="px-3 py-3">{booking.packageName}</td>
                  <td className="px-3 py-3">{booking.travelerCount}</td>
                  <td className="px-3 py-3">{booking.status}</td>
                  <td className="px-3 py-3">{booking.currencyCode} {booking.balance}</td>
                </tr>
              ))}</tbody>
            </table></div>
      )}
      {tab === 'vouchers' && vouchers.data && (
        vouchers.data.length === 0
          ? <p className="text-sm text-gray-600">No vouchers have been issued.</p>
          : <ul className="divide-y rounded-lg border border-gray-200 bg-white">{vouchers.data.map(voucher => (
              <li key={voucher.id} className="flex items-center justify-between px-4 py-3 text-sm">
                <span className="font-medium">{voucher.voucherNumber}</span><span className="text-gray-600">{voucher.status}</span>
              </li>
            ))}</ul>
      )}
      {tab === 'statements' && statements.data && (
        statements.data.length === 0
          ? <p className="text-sm text-gray-600">No commission statements yet.</p>
          : <ul className="divide-y rounded-lg border border-gray-200 bg-white">{statements.data.map(statement => (
              <li key={statement.id} className="flex items-center justify-between gap-4 px-4 py-3 text-sm">
                <span>Commission: {statement.currencyCode} {statement.commissionAmount}</span>
                <span className="text-gray-600">{statement.invoiceStatus} · balance {statement.invoiceBalance}</span>
              </li>
            ))}</ul>
      )}
    </main>
  );
}
