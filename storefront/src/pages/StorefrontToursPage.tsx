import { useEffect, useMemo, useState, type FormEvent } from 'react';
import { Link } from 'react-router-dom';
import { StorefrontCategoryNavigation } from '../components/StorefrontCategoryNavigation';
import { useCustomerAuth } from '../hooks/useCustomerAuth';
import { useStorefrontSettings } from '../hooks/useStorefrontSettings';
import { api } from '../lib/api';

interface TourDeparture {
  id: string;
  startsOn: string;
  endsOn: string;
  remainingCapacity: number;
  currencyCode: string;
  pricePerTraveler: number;
}

interface TourPackage {
  id: string;
  name: string;
  description: string | null;
  durationDays: number;
  currencyCode: string;
  destinationName: string;
  countryCode: string | null;
  depositPercentage: number;
  departures: TourDeparture[];
}

interface TourTraveler {
  firstName: string;
  lastName: string;
  dateOfBirth: string;
  email: string;
  phone: string;
}

interface PaymentOptions {
  provider: string;
  partners: { code: string; accountType: string; name: string | null }[];
  supportsHostedCardCheckout: boolean;
}

interface TourBooking {
  id: string;
  bookingReference: string;
  status: string;
  packageName: string;
  destinationName: string;
  startsOn: string;
  endsOn: string;
  travelerCount: number;
  totalAmount: number;
  depositRequiredAmount: number;
  amountPaid: number;
  currencyCode: string;
}

interface TourBookingPayment {
  id: string;
  bookingReference: string;
  status: string;
  bookingStatus: string;
  depositAmount: number;
  currency: string;
  paymentAttemptId: string | null;
  clientSecret: string | null;
  redirectHtml: string | null;
}

function formatCurrency(amount: number, currencyCode: string) {
  return new Intl.NumberFormat(undefined, { style: 'currency', currency: currencyCode }).format(amount);
}

function initialTraveler(email: string): TourTraveler {
  return { firstName: '', lastName: '', dateOfBirth: '', email, phone: '' };
}

export function StorefrontToursPage() {
  const { session } = useCustomerAuth();
  const { settings, services, servicesError } = useStorefrontSettings();
  const [packages, setPackages] = useState<TourPackage[]>([]);
  const [bookings, setBookings] = useState<TourBooking[]>([]);
  const [selectedDepartureId, setSelectedDepartureId] = useState('');
  const [travelers, setTravelers] = useState<TourTraveler[]>([initialTraveler(session?.email ?? '')]);
  const [paymentOptions, setPaymentOptions] = useState<PaymentOptions | null>(null);
  const [channel, setChannel] = useState<'mobile_money' | 'card'>('mobile_money');
  const [partnerCode, setPartnerCode] = useState('');
  const [accountNumber, setAccountNumber] = useState('');
  const [accountName, setAccountName] = useState('');
  const [paymentEmail, setPaymentEmail] = useState(session?.email ?? '');
  const [expiryDateMonth, setExpiryDateMonth] = useState('');
  const [expiryDateYear, setExpiryDateYear] = useState('');
  const [cvv, setCvv] = useState('');
  const [payment, setPayment] = useState<TourBookingPayment | null>(null);
  const [loadingCatalog, setLoadingCatalog] = useState(true);
  const [loadingBookings, setLoadingBookings] = useState(false);
  const [loadingPaymentOptions, setLoadingPaymentOptions] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [catalogError, setCatalogError] = useState<string | null>(null);
  const [bookingsError, setBookingsError] = useState<string | null>(null);
  const [paymentOptionsError, setPaymentOptionsError] = useState<string | null>(null);
  const [bookingError, setBookingError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  const selected = useMemo(() => packages
    .flatMap(item => item.departures.map(departure => ({ package: item, departure })))
    .find(item => item.departure.id === selectedDepartureId) ?? null,
  [packages, selectedDepartureId]);
  const total = selected ? selected.departure.pricePerTraveler * travelers.length : 0;
  const depositDue = selected
    ? Math.min(total, Math.round(total * selected.package.depositPercentage) / 100)
    : 0;
  const matchingPartners = useMemo(() => paymentOptions?.partners.filter(partner => {
    const type = partner.accountType.toLowerCase();
    return channel === 'card' ? type.includes('card') : type.includes('momo') || type.includes('mobile');
  }) ?? [], [channel, paymentOptions?.partners]);
  const usesHostedCardCheckout = channel === 'card'
    && !!paymentOptions?.supportsHostedCardCheckout
    && !partnerCode;

  useEffect(() => {
    if (session?.email) {
      setPaymentEmail(session.email);
      setTravelers(current => current.map((traveler, index) =>
        index === 0 && !traveler.email ? { ...traveler, email: session.email } : traveler));
    }
  }, [session?.email]);

  useEffect(() => {
    let active = true;
    if (!services) {
      setLoadingCatalog(false);
      if (servicesError) setCatalogError(`Service categories could not be loaded: ${servicesError}`);
      return () => { active = false; };
    }
    if (!services.tourPackages) {
      setPackages([]);
      setLoadingCatalog(false);
      return () => { active = false; };
    }

    setLoadingCatalog(true);
    setCatalogError(null);
    api.get<TourPackage[]>('/tours')
      .then(items => { if (active) setPackages(items); })
      .catch(error => {
        if (active) setCatalogError(error instanceof Error ? error.message : 'Tour packages could not be loaded.');
      })
      .finally(() => { if (active) setLoadingCatalog(false); });
    return () => { active = false; };
  }, [services, servicesError]);

  async function loadBookings() {
    if (!session) {
      setBookings([]);
      return;
    }
    setLoadingBookings(true);
    setBookingsError(null);
    try {
      setBookings(await api.get<TourBooking[]>('/tours/bookings'));
    } catch (error) {
      setBookingsError(error instanceof Error ? error.message : 'Your tour bookings could not be loaded.');
    } finally {
      setLoadingBookings(false);
    }
  }

  useEffect(() => {
    void loadBookings();
  }, [session]);

  useEffect(() => {
    let active = true;
    if (!session || !selected || depositDue <= 0) {
      setPaymentOptions(null);
      setPaymentOptionsError(null);
      return () => { active = false; };
    }

    setLoadingPaymentOptions(true);
    setPaymentOptionsError(null);
    api.get<PaymentOptions>('/tours/payment-options')
      .then(options => { if (active) setPaymentOptions(options); })
      .catch(error => {
        if (active) setPaymentOptionsError(error instanceof Error ? error.message : 'Payment providers could not be loaded.');
      })
      .finally(() => { if (active) setLoadingPaymentOptions(false); });
    return () => { active = false; };
  }, [session, selected?.departure.id, depositDue]);

  useEffect(() => {
    if (partnerCode === '__hosted__' && channel === 'card' && paymentOptions?.supportsHostedCardCheckout) return;
    if (matchingPartners.some(partner => partner.code === partnerCode)) return;
    setPartnerCode(matchingPartners[0]?.code
      ?? (channel === 'card' && paymentOptions?.supportsHostedCardCheckout ? '__hosted__' : ''));
  }, [channel, matchingPartners, partnerCode, paymentOptions?.supportsHostedCardCheckout]);

  useEffect(() => {
    const attemptId = payment?.paymentAttemptId;
    if (!attemptId || payment.status.toLowerCase() !== 'pending') return;
    const timer = window.setInterval(() => {
      void api.post<{ status: string; bookingId: string; bookingStatus: string }>(
        `/tours/payment-attempts/${attemptId}/refresh`,
      ).then(result => {
        setPayment(current => current
          ? { ...current, status: result.status, bookingStatus: result.bookingStatus }
          : current);
        if (result.status.toLowerCase() !== 'pending') {
          setMessage(result.status.toLowerCase() === 'succeeded'
            ? result.bookingStatus === 'Pending'
              ? 'Payment was received. The tenant is completing the booking record.'
              : 'Deposit received. Your tour booking is secured.'
            : `Payment status: ${result.status}.`);
          void loadBookings();
        }
      }).catch(error => setBookingError(
        error instanceof Error ? error.message : 'Could not refresh the tour payment status.',
      ));
    }, 5000);
    return () => window.clearInterval(timer);
  }, [payment?.paymentAttemptId, payment?.status]);

  function updateTraveler(index: number, field: keyof TourTraveler, value: string) {
    setTravelers(current => current.map((traveler, travelerIndex) =>
      travelerIndex === index ? { ...traveler, [field]: value } : traveler));
  }

  function selectDeparture(departureId: string, remainingCapacity: number) {
    setSelectedDepartureId(departureId);
    setTravelers(current => current.slice(0, Math.max(1, Math.min(current.length, remainingCapacity))));
    setPayment(null);
    setMessage(null);
    setBookingError(null);
  }

  async function handleBooking(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!selected || !session) return;
    if (depositDue > 0 && (!paymentOptions || !partnerCode)) {
      setBookingError(paymentOptionsError ?? 'Choose an available payment provider to continue.');
      return;
    }
    setSubmitting(true);
    setBookingError(null);
    setMessage(null);
    try {
      const collection = depositDue > 0 ? {
        channel,
        partnerCode: partnerCode === '__hosted__' ? undefined : partnerCode,
        accountNumber: usesHostedCardCheckout ? undefined : accountNumber || undefined,
        accountName: accountName || undefined,
        email: paymentEmail || session.email,
        expiryDateMonth: Number(expiryDateMonth) || 0,
        expiryDateYear: Number(expiryDateYear) || 0,
        cvv: cvv || undefined,
      } : null;
      const result = await api.post<TourBookingPayment>('/tours/bookings', {
        idempotencyKey: crypto.randomUUID(),
        departureId: selected.departure.id,
        travelers: travelers.map(traveler => ({
          firstName: traveler.firstName.trim(),
          lastName: traveler.lastName.trim(),
          dateOfBirth: traveler.dateOfBirth || null,
          email: traveler.email.trim() || null,
          phone: traveler.phone.trim() || null,
        })),
        collection,
      });
      setPayment(result);
      setMessage(result.paymentAttemptId
        ? result.status.toLowerCase() === 'succeeded'
          ? 'Deposit received. Your tour booking is secured.'
          : 'Deposit collection started. Your places are held while the provider confirms payment.'
        : 'Your tour booking is confirmed.');
      setAccountNumber('');
      setCvv('');
      await loadBookings();
    } catch (error) {
      setBookingError(error instanceof Error ? error.message : 'The tour booking could not be completed.');
    } finally {
      setSubmitting(false);
    }
  }

  if (services && !services.tourPackages) {
    return (
      <div className="min-h-screen">
        <header className="border-b px-4 py-4 sm:px-6">
          <Link to="/" className="font-semibold text-lg text-gray-900">{settings?.shopName || 'Storefront'}</Link>
        </header>
        <StorefrontCategoryNavigation active="tours" />
        <main className="mx-auto max-w-3xl px-4 py-16 text-center sm:px-6">
          <h1 className="text-2xl font-semibold text-gray-900">Tours aren't available here</h1>
          <p className="mt-3 text-sm text-gray-600">This tenant does not currently offer tour packages through its storefront.</p>
        </main>
      </div>
    );
  }

  return (
    <div className="min-h-screen pb-12">
      <header className="flex flex-wrap items-center justify-between gap-3 border-b px-4 py-4 sm:px-6">
        <div>
          <Link to="/" className="font-semibold text-lg text-gray-900">{settings?.shopName || 'Storefront'}</Link>
          {settings?.tagline && <p className="text-xs text-gray-500">{settings.tagline}</p>}
        </div>
        <nav className="flex flex-wrap items-center gap-4 text-sm">
          {session ? (
            <>
              <Link to="/reservations" className="text-brand-700">Reservations</Link>
              <span className="text-gray-600">{session.email}</span>
            </>
          ) : (
            <>
              <Link to="/login" state={{ from: '/tours' }} className="text-brand-700">Log in to book</Link>
              <Link to="/register" className="text-brand-700">Create an account</Link>
            </>
          )}
        </nav>
      </header>
      <StorefrontCategoryNavigation active="tours" />

      <main className="mx-auto grid max-w-7xl gap-10 px-4 py-8 sm:px-6 lg:grid-cols-[minmax(0,1.3fr)_minmax(18rem,0.7fr)]">
        <section>
          <div className="mb-7 max-w-2xl">
            <h1 className="text-3xl font-semibold tracking-tight text-gray-900">Find your next tour</h1>
            <p className="mt-2 text-sm leading-6 text-gray-600">
              Browse published packages and open departures. Bookings are held while the configured deposit is confirmed.
            </p>
          </div>

          {!services ? (
            <p role="status" className="rounded-xl border border-gray-200 bg-white p-5 text-sm text-gray-600">
              Tour listings will appear once storefront service availability can be verified.
            </p>
          ) : catalogError ? (
            <p role="alert" className="mb-5 text-sm text-red-700">{catalogError}</p>
          ) : loadingCatalog ? (
            <p role="status" className="text-sm text-gray-600">Loading available tours...</p>
          ) : packages.length === 0 ? (
            <p className="rounded-xl border border-gray-200 bg-white p-5 text-sm text-gray-600">
              No published tours with open future departures are available right now.
            </p>
          ) : (
            <div className="space-y-5">
              {packages.map(item => (
                <article key={item.id} className="rounded-xl border border-gray-200 bg-white p-5 sm:p-6">
                  <div className="flex flex-wrap items-start justify-between gap-3">
                    <div>
                      <h2 className="text-xl font-semibold text-gray-900">{item.name}</h2>
                      <p className="mt-1 text-sm text-gray-600">
                        {item.destinationName}{item.countryCode ? ` / ${item.countryCode}` : ''} / {item.durationDays} days
                      </p>
                    </div>
                    <p className="text-xs text-gray-500">
                      {item.depositPercentage}% deposit at booking
                    </p>
                  </div>
                  {item.description && <p className="mt-3 max-w-prose text-sm leading-6 text-gray-700">{item.description}</p>}
                  <div className="mt-5 border-t border-gray-100 pt-4">
                    <h3 className="text-sm font-semibold text-gray-800">Upcoming departures</h3>
                    <ul className="mt-3 divide-y divide-gray-100">
                      {item.departures.map(departure => (
                        <li key={departure.id} className="flex flex-wrap items-center justify-between gap-3 py-3">
                          <div>
                            <p className="text-sm font-medium text-gray-900">
                              {new Date(`${departure.startsOn}T00:00:00`).toLocaleDateString()} - {new Date(`${departure.endsOn}T00:00:00`).toLocaleDateString()}
                            </p>
                            <p className="mt-1 text-xs text-gray-500">
                              {departure.remainingCapacity} place{departure.remainingCapacity === 1 ? '' : 's'} available
                            </p>
                          </div>
                          <div className="flex items-center gap-4">
                            <p className="text-sm font-medium text-gray-800">
                              {formatCurrency(departure.pricePerTraveler, departure.currencyCode)} <span className="font-normal text-gray-500">per traveler</span>
                            </p>
                            <button
                              type="button"
                              onClick={() => selectDeparture(departure.id, departure.remainingCapacity)}
                              aria-pressed={selectedDepartureId === departure.id}
                              className={`min-h-10 rounded-lg px-4 text-sm font-medium focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 ${
                                selectedDepartureId === departure.id
                                  ? 'bg-brand-700 text-white'
                                  : 'border border-brand-700 text-brand-700 hover:bg-brand-50'
                              }`}
                            >
                              {selectedDepartureId === departure.id ? 'Selected' : 'Choose'}
                            </button>
                          </div>
                        </li>
                      ))}
                    </ul>
                  </div>
                </article>
              ))}
            </div>
          )}

          {selected && (
            <section className="mt-8 rounded-xl border border-gray-200 bg-white p-5 sm:p-6">
              <h2 className="text-xl font-semibold text-gray-900">Book {selected.package.name}</h2>
              <p className="mt-1 text-sm text-gray-600">
                {selected.package.destinationName} / {new Date(`${selected.departure.startsOn}T00:00:00`).toLocaleDateString()}
              </p>
              {!session ? (
                <p className="mt-5 rounded-lg bg-gray-50 p-4 text-sm text-gray-700">
                  <Link to="/login" state={{ from: '/tours' }} className="font-medium text-brand-700 underline underline-offset-2">Log in</Link>
                  {' '}or <Link to="/register" className="font-medium text-brand-700 underline underline-offset-2">create a customer account</Link> to book this departure.
                </p>
              ) : (
                <form onSubmit={event => void handleBooking(event)} className="mt-5 space-y-5">
                  <fieldset className="space-y-3">
                    <legend className="text-sm font-semibold text-gray-800">Traveler details</legend>
                    {travelers.map((traveler, index) => (
                      <div key={index} className="grid gap-3 rounded-lg border border-gray-100 p-4 sm:grid-cols-2">
                        <p className="text-sm font-medium text-gray-700 sm:col-span-2">Traveler {index + 1}</p>
                        <label className="text-sm text-gray-700">
                          First name
                          <input required maxLength={100} autoComplete={index === 0 ? 'given-name' : 'off'}
                            value={traveler.firstName} onChange={event => updateTraveler(index, 'firstName', event.target.value)}
                            className="mt-1 w-full rounded-lg border px-3 py-2" />
                        </label>
                        <label className="text-sm text-gray-700">
                          Last name
                          <input required maxLength={100} autoComplete={index === 0 ? 'family-name' : 'off'}
                            value={traveler.lastName} onChange={event => updateTraveler(index, 'lastName', event.target.value)}
                            className="mt-1 w-full rounded-lg border px-3 py-2" />
                        </label>
                        <label className="text-sm text-gray-700">
                          Date of birth <span className="text-gray-500">(optional)</span>
                          <input type="date" max={new Date().toISOString().slice(0, 10)}
                            value={traveler.dateOfBirth} onChange={event => updateTraveler(index, 'dateOfBirth', event.target.value)}
                            className="mt-1 w-full rounded-lg border px-3 py-2" />
                        </label>
                        <label className="text-sm text-gray-700">
                          Email <span className="text-gray-500">(optional)</span>
                          <input type="email" maxLength={254} autoComplete="email"
                            value={traveler.email} onChange={event => updateTraveler(index, 'email', event.target.value)}
                            className="mt-1 w-full rounded-lg border px-3 py-2" />
                        </label>
                        <label className="text-sm text-gray-700 sm:col-span-2">
                          Phone <span className="text-gray-500">(optional)</span>
                          <input type="tel" maxLength={50} autoComplete="tel"
                            value={traveler.phone} onChange={event => updateTraveler(index, 'phone', event.target.value)}
                            className="mt-1 w-full rounded-lg border px-3 py-2" />
                        </label>
                        {travelers.length > 1 && (
                          <button type="button" onClick={() => setTravelers(current => current.filter((_, i) => i !== index))}
                            className="justify-self-start text-sm text-red-700 underline underline-offset-2 sm:col-span-2">
                            Remove traveler
                          </button>
                        )}
                      </div>
                    ))}
                    {travelers.length < selected.departure.remainingCapacity && (
                      <button type="button" onClick={() => setTravelers(current => [...current, initialTraveler('')])}
                        className="text-sm font-medium text-brand-700 underline underline-offset-2">
                        Add another traveler
                      </button>
                    )}
                  </fieldset>

                  {depositDue > 0 && (
                    <section className="space-y-4 rounded-lg border border-gray-200 bg-gray-50 p-4">
                      <div className="flex flex-wrap justify-between gap-2 text-sm">
                        <span className="text-gray-700">{travelers.length} traveler{travelers.length === 1 ? '' : 's'} - Total {formatCurrency(total, selected.departure.currencyCode)}</span>
                        <span className="font-semibold text-gray-900">Deposit due now {formatCurrency(depositDue, selected.departure.currencyCode)}</span>
                      </div>
                      {loadingPaymentOptions && <p role="status" className="text-sm text-gray-600">Loading tenant payment providers...</p>}
                      {paymentOptionsError && <p role="alert" className="text-sm text-red-700">{paymentOptionsError}</p>}
                      {paymentOptions && (
                        <>
                          <div className="grid gap-3 sm:grid-cols-2">
                            <label className="text-sm font-medium text-gray-700">
                              Payment method
                              <select value={channel} onChange={event => {
                                setChannel(event.target.value as 'mobile_money' | 'card');
                                setPartnerCode('');
                              }} className="mt-1 w-full rounded-lg border px-3 py-2">
                                <option value="mobile_money">Mobile money</option>
                                <option value="card">Card</option>
                              </select>
                            </label>
                            <label className="text-sm font-medium text-gray-700">
                              Provider
                              <select required value={partnerCode} onChange={event => setPartnerCode(event.target.value)}
                                className="mt-1 w-full rounded-lg border px-3 py-2">
                                <option value="">Choose provider</option>
                                {matchingPartners.map(partner => (
                                  <option key={partner.code} value={partner.code}>{partner.name || partner.code}</option>
                                ))}
                                {channel === 'card' && paymentOptions.supportsHostedCardCheckout
                                  && <option value="__hosted__">Secure hosted card checkout</option>}
                              </select>
                            </label>
                          </div>
                          {channel === 'mobile_money' ? (
                            <>
                              <label className="block text-sm text-gray-700">
                                Payer mobile number
                                <input required type="tel" autoComplete="tel" value={accountNumber}
                                  onChange={event => setAccountNumber(event.target.value)}
                                  className="mt-1 w-full rounded-lg border px-3 py-2" />
                              </label>
                              <label className="block text-sm text-gray-700">
                                Account holder name
                                <input value={accountName} onChange={event => setAccountName(event.target.value)}
                                  className="mt-1 w-full rounded-lg border px-3 py-2" />
                              </label>
                            </>
                          ) : usesHostedCardCheckout ? (
                            <label className="block text-sm text-gray-700">
                              Email for secure checkout
                              <input required type="email" autoComplete="email" value={paymentEmail}
                                onChange={event => setPaymentEmail(event.target.value)}
                                className="mt-1 w-full rounded-lg border px-3 py-2" />
                            </label>
                          ) : (
                            <>
                              <label className="block text-sm text-gray-700">
                                Cardholder name
                                <input autoComplete="cc-name" value={accountName} onChange={event => setAccountName(event.target.value)}
                                  className="mt-1 w-full rounded-lg border px-3 py-2" />
                              </label>
                              <label className="block text-sm text-gray-700">
                                Email
                                <input type="email" autoComplete="email" value={paymentEmail}
                                  onChange={event => setPaymentEmail(event.target.value)}
                                  className="mt-1 w-full rounded-lg border px-3 py-2" />
                              </label>
                              <label className="block text-sm text-gray-700">
                                Card number
                                <input required inputMode="numeric" autoComplete="cc-number" value={accountNumber}
                                  onChange={event => setAccountNumber(event.target.value)}
                                  className="mt-1 w-full rounded-lg border px-3 py-2" />
                              </label>
                              <div className="grid grid-cols-3 gap-3">
                                <label className="text-sm text-gray-700">Month
                                  <input required inputMode="numeric" autoComplete="cc-exp-month" value={expiryDateMonth}
                                    onChange={event => setExpiryDateMonth(event.target.value)} placeholder="MM"
                                    className="mt-1 w-full rounded-lg border px-3 py-2" />
                                </label>
                                <label className="text-sm text-gray-700">Year
                                  <input required inputMode="numeric" autoComplete="cc-exp-year" value={expiryDateYear}
                                    onChange={event => setExpiryDateYear(event.target.value)} placeholder="YYYY"
                                    className="mt-1 w-full rounded-lg border px-3 py-2" />
                                </label>
                                <label className="text-sm text-gray-700">CVV
                                  <input required inputMode="numeric" autoComplete="cc-csc" value={cvv}
                                    onChange={event => setCvv(event.target.value)}
                                    className="mt-1 w-full rounded-lg border px-3 py-2" />
                                </label>
                              </div>
                            </>
                          )}
                        </>
                      )}
                    </section>
                  )}

                  {bookingError && <p role="alert" className="text-sm text-red-700">{bookingError}</p>}
                  <button type="submit"
                    disabled={submitting || !!payment?.paymentAttemptId && payment.status.toLowerCase() === 'pending'
                      || depositDue > 0 && (loadingPaymentOptions || !!paymentOptionsError || !paymentOptions || !partnerCode)}
                    className="min-h-11 rounded-lg bg-brand-700 px-5 py-3 text-sm font-semibold text-white hover:bg-brand-800 disabled:cursor-not-allowed disabled:opacity-50">
                    {submitting ? 'Submitting booking...' : depositDue > 0 ? `Book and pay ${formatCurrency(depositDue, selected.departure.currencyCode)}` : 'Confirm booking'}
                  </button>
                  <p className="text-xs leading-5 text-gray-500">
                    {depositDue > 0
                      ? 'The booking is secured when the provider confirms the deposit. Your remaining balance is due to the tenant.'
                      : 'No deposit is configured for this departure; your booking will be confirmed without an online charge.'}
                  </p>
                </form>
              )}
            </section>
          )}
        </section>

        <aside className="lg:pt-1">
          {payment && (
            <section aria-live="polite" className="mb-7 rounded-xl border border-brand-200 bg-brand-50 p-5">
              <h2 className="text-lg font-semibold text-gray-900">Booking {payment.bookingReference}</h2>
              <p className="mt-2 text-sm text-gray-700">
                {payment.paymentAttemptId
                  ? `Payment status: ${payment.status}. Booking status: ${payment.bookingStatus}.`
                  : `Booking status: ${payment.bookingStatus}.`}
              </p>
              {payment.paymentAttemptId && (
                <p className="mt-1 text-sm text-gray-700">
                  Deposit: {formatCurrency(payment.depositAmount, payment.currency)}
                </p>
              )}
              {payment.status.toLowerCase() === 'pending' && (
                <p className="mt-2 text-xs leading-5 text-gray-600">Your places are held while the payment provider confirms this payment.</p>
              )}
              {payment.status.toLowerCase() === 'succeeded' && payment.bookingStatus === 'Pending' && (
                <p className="mt-2 text-xs leading-5 text-gray-600">The payment is recorded and awaiting the tenant's finance posting before the booking is confirmed.</p>
              )}
              {payment.clientSecret && (
                <a href={payment.clientSecret} target="_blank" rel="noreferrer"
                  className="mt-3 inline-flex text-sm font-medium text-brand-800 underline underline-offset-2">
                  Continue to secure provider checkout
                </a>
              )}
              {payment.redirectHtml && (
                <iframe title="Secure payment verification" sandbox="allow-forms allow-scripts allow-top-navigation-by-user-activation"
                  srcDoc={payment.redirectHtml} className="mt-3 h-72 w-full rounded-md border bg-white" />
              )}
              {message && <p role="status" className="mt-3 text-sm text-gray-700">{message}</p>}
            </section>
          )}

          <section>
            <div className="flex items-center justify-between gap-3">
              <h2 className="text-lg font-semibold text-gray-900">My tour bookings</h2>
              {session && <button type="button" onClick={() => void loadBookings()} className="text-sm text-brand-700 underline underline-offset-2">Refresh</button>}
            </div>
            {bookingsError && <p role="alert" className="mt-3 text-sm text-red-700">{bookingsError}</p>}
            {!session ? (
              <p className="mt-3 text-sm text-gray-600">Log in to see bookings linked to your customer account.</p>
            ) : loadingBookings ? (
              <p role="status" className="mt-3 text-sm text-gray-600">Loading your bookings...</p>
            ) : bookings.length === 0 ? (
              <p className="mt-3 text-sm text-gray-600">Your tour bookings will appear here.</p>
            ) : (
              <ul className="mt-3 divide-y divide-gray-200 border-y border-gray-200">
                {bookings.map(booking => (
                  <li key={booking.id} className="py-4">
                    <p className="font-medium text-gray-900">{booking.packageName}</p>
                    <p className="mt-1 text-sm text-gray-600">
                      {booking.destinationName} / {new Date(`${booking.startsOn}T00:00:00`).toLocaleDateString()}
                    </p>
                    <div className="mt-2 flex flex-wrap justify-between gap-2 text-xs text-gray-600">
                      <span>{booking.bookingReference} / {booking.status}</span>
                      <span>{booking.travelerCount} travelers</span>
                    </div>
                    <p className="mt-1 text-xs text-gray-600">
                      Deposit {formatCurrency(booking.depositRequiredAmount, booking.currencyCode)} / Paid {formatCurrency(booking.amountPaid, booking.currencyCode)}
                    </p>
                  </li>
                ))}
              </ul>
            )}
          </section>
        </aside>
      </main>
    </div>
  );
}
