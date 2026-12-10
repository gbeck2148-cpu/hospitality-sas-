import { useEffect, useState, type FormEvent } from 'react';
import { Compass, Plus } from 'lucide-react';
import { EmptyState, ErrorBanner, LoadingSpinner } from '../../components/shared';
import { useApi } from '../../hooks/useApi';
import { useMyPermissions } from '../../hooks/useMyPermissions';
import { useEntitlements } from '../../hooks/useEntitlements';
import { IncentiveEligibilityFields } from '../../components/incentives/IncentiveEligibilityFields';
import { incentiveEligibilitiesApi } from '../../lib/services';
import {
  tourismApi,
  type TourismDestinationDto,
} from '../../lib/services';

type PackageDraft = {
  destinationId: string;
  code: string;
  name: string;
  description: string;
  durationDays: string;
  currencyCode: string;
};

const initialPackageDraft: PackageDraft = {
  destinationId: '',
  code: '',
  name: '',
  description: '',
  durationDays: '1',
  currencyCode: 'USD',
};

export function TourismPackagesPanel() {
  const { canAccessAction } = useMyPermissions();
  const { hasModule } = useEntitlements();
  const canListPackages = canAccessAction('Tourism', 'ListPackages');
  const canCreatePackages = canAccessAction('Tourism', 'SavePackage', 'POST');
  const canListDestinations = canAccessAction('Tourism', 'ListDestinations');
  const canCreateDestinations = canAccessAction('Tourism', 'CreateDestination', 'POST');
  const packages = useApi(tourismApi.packages, [], canListPackages);
  const destinations = useApi(tourismApi.destinations, [], canListDestinations);

  const [showPackageForm, setShowPackageForm] = useState(false);
  const [packageDraft, setPackageDraft] = useState(initialPackageDraft);
  const [packageSaving, setPackageSaving] = useState(false);
  const [packageError, setPackageError] = useState<string | null>(null);
  const [packageSuccess, setPackageSuccess] = useState<string | null>(null);
  const [packageIncentiveSelection, setPackageIncentiveSelection] = useState({
    promotionIds: [] as string[], loyaltyProgramIds: [] as string[], acceptGiftCards: false,
  });
  const [showDestinationForm, setShowDestinationForm] = useState(false);
  const [destinationName, setDestinationName] = useState('');
  const [destinationCountryCode, setDestinationCountryCode] = useState('');
  const [destinationDescription, setDestinationDescription] = useState('');
  const [destinationImageFile, setDestinationImageFile] = useState<File | null>(null);
  const [destinationImagePreview, setDestinationImagePreview] = useState<string | null>(null);
  const [destinationSaving, setDestinationSaving] = useState(false);
  const [destinationError, setDestinationError] = useState<string | null>(null);
  const [destinationSuccess, setDestinationSuccess] = useState<string | null>(null);
  const [createdDestination, setCreatedDestination] = useState<TourismDestinationDto | null>(null);

  useEffect(() => {
    if (!destinationImageFile) {
      setDestinationImagePreview(null);
      return;
    }

    const previewUrl = URL.createObjectURL(destinationImageFile);
    setDestinationImagePreview(previewUrl);
    return () => URL.revokeObjectURL(previewUrl);
  }, [destinationImageFile]);

  if (!canListPackages && !canCreatePackages) return null;

  const destinationOptions = (destinations.data ?? []).filter(destination => destination.isActive);
  if (createdDestination && !destinationOptions.some(destination => destination.id === createdDestination.id)) {
    destinationOptions.push(createdDestination);
  }

  const updatePackageDraft = (field: keyof PackageDraft, value: string) => {
    setPackageDraft(current => ({ ...current, [field]: value }));
  };

  const handleCreatePackage = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setPackageError(null);
    setPackageSuccess(null);

    const name = packageDraft.name.trim();
    const code = packageDraft.code.trim();
    const currencyCode = packageDraft.currencyCode.trim().toUpperCase();
    const durationDays = Number(packageDraft.durationDays);
    if (!name || !code) {
      setPackageError('Enter a package name and code.');
      return;
    }
    if (!packageDraft.destinationId || !destinationOptions.some(destination => destination.id === packageDraft.destinationId)) {
      setPackageError('Select an active destination before saving this package.');
      return;
    }
    if (!Number.isInteger(durationDays) || durationDays < 1) {
      setPackageError('Duration must be a whole number of at least one day.');
      return;
    }
    if (!/^[A-Z]{3}$/.test(currencyCode)) {
      setPackageError('Enter a three-letter currency code, such as USD or GHS.');
      return;
    }

    setPackageSaving(true);
    try {
      const savedPackage = await tourismApi.savePackage({
        destinationId: packageDraft.destinationId,
        code,
        name,
        description: packageDraft.description.trim() || null,
        durationDays,
        currencyCode,
      });
      if (hasModule('crm_loyalty_giftcards')) {
        await incentiveEligibilitiesApi.save({
          targetType: 'TourismPackage', targetId: savedPackage.id, ...packageIncentiveSelection,
        });
      }
      setShowPackageForm(false);
      setPackageDraft(current => ({ ...initialPackageDraft, destinationId: current.destinationId }));
      setPackageIncentiveSelection({ promotionIds: [], loyaltyProgramIds: [], acceptGiftCards: false });
      setPackageSuccess(`Draft package "${name}" created.`);
      void packages.refresh();
    } catch (reason: unknown) {
      setPackageError(reason instanceof Error ? reason.message : 'The tour package could not be saved.');
    } finally {
      setPackageSaving(false);
    }
  };

  const handleCreateDestination = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setDestinationError(null);
    setDestinationSuccess(null);
    const name = destinationName.trim();
    if (!name) {
      setDestinationError('Enter a destination name.');
      return;
    }

    const countryCode = destinationCountryCode.trim().toUpperCase();
    if (countryCode && !/^[A-Z]{2}$/.test(countryCode)) {
      setDestinationError('Country code must be a two-letter ISO code.');
      return;
    }
    if (destinationImageFile && destinationImageFile.size > 10 * 1024 * 1024) {
      setDestinationError('Choose an image smaller than 10 MB.');
      return;
    }
    if (destinationImageFile
      && !['image/jpeg', 'image/png', 'image/webp', 'image/gif'].includes(destinationImageFile.type)) {
      setDestinationError('Choose a JPEG, PNG, WebP, or GIF image.');
      return;
    }

    setDestinationSaving(true);
    try {
      const imageFileId = destinationImageFile
        ? (await tourismApi.uploadDestinationImage(destinationImageFile)).fileId
        : undefined;
      const { id } = await tourismApi.createDestination({
        name,
        countryCode: countryCode || null,
        description: destinationDescription.trim() || null,
        ...(imageFileId ? { imageFileId } : {}),
      });
      const destination: TourismDestinationDto = {
        id,
        name,
        countryCode: countryCode || null,
        description: destinationDescription.trim() || null,
        isActive: true,
      };
      setCreatedDestination(destination);
      setPackageDraft(current => ({ ...current, destinationId: id }));
      setShowDestinationForm(false);
      setDestinationName('');
      setDestinationCountryCode('');
      setDestinationDescription('');
      setDestinationImageFile(null);
      setDestinationSuccess(`Destination "${name}" added.`);
      void destinations.refresh();
    } catch (reason: unknown) {
      setDestinationError(reason instanceof Error ? reason.message : 'The destination could not be saved.');
    } finally {
      setDestinationSaving(false);
    }
  };

  return (
    <section aria-labelledby="tourism-packages-heading" className="space-y-4">
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h2 id="tourism-packages-heading" className="text-xl font-semibold text-gray-950">Tour packages</h2>
          <p className="mt-1 text-sm text-gray-600">Create and track tour package drafts for your destinations.</p>
        </div>
        {canCreatePackages && (
          <button
            type="button"
            className="btn-primary inline-flex items-center gap-2"
            aria-expanded={showPackageForm}
            aria-controls="tourism-package-form"
            onClick={() => {
              setShowPackageForm(true);
              setPackageError(null);
              setPackageSuccess(null);
            }}
          >
            <Plus size={16} aria-hidden="true" />
            New package
          </button>
        )}
      </header>

      {packageSuccess && <p role="status" className="rounded-lg border border-green-200 bg-green-50 p-3 text-sm text-green-800">{packageSuccess}</p>}

      {showPackageForm && canCreatePackages && (
        <div id="tourism-package-form" className="card space-y-4">
          <div>
            <h3 className="text-base font-semibold text-gray-900">Create a draft package</h3>
            <p className="mt-1 text-sm text-gray-600">Add a destination, package code, duration, and currency. New packages are saved as drafts.</p>
          </div>

          {packageError && <ErrorBanner error={packageError} />}
          {destinationError && <ErrorBanner error={destinationError} />}
          {destinationSuccess && <p role="status" className="text-sm text-green-800">{destinationSuccess}</p>}

          {showDestinationForm && canCreateDestinations && (
            <form
              aria-label="Add tourism destination"
              className="space-y-4 rounded-lg border border-gray-200 bg-gray-50 p-4"
              onSubmit={handleCreateDestination}
            >
              <h4 className="text-sm font-semibold text-gray-900">Add a destination</h4>
              <div className="grid gap-4 sm:grid-cols-2">
                <label className="block text-sm font-medium text-gray-700">
                  Destination name
                  <input
                    className="input-field mt-1"
                    value={destinationName}
                    maxLength={160}
                    required
                    onChange={event => setDestinationName(event.target.value)}
                  />
                </label>
                <label className="block text-sm font-medium text-gray-700">
                  Country code <span className="font-normal text-gray-500">optional</span>
                  <input
                    className="input-field mt-1"
                    value={destinationCountryCode}
                    placeholder="GH"
                    maxLength={2}
                    onChange={event => setDestinationCountryCode(event.target.value)}
                  />
                </label>
                <label className="block text-sm font-medium text-gray-700 sm:col-span-2">
                  Description <span className="font-normal text-gray-500">optional</span>
                  <textarea
                    className="input-field mt-1 min-h-24"
                    value={destinationDescription}
                    onChange={event => setDestinationDescription(event.target.value)}
                  />
                </label>
                <label htmlFor="destination-image" className="block text-sm font-medium text-gray-700 sm:col-span-2">
                  Destination image <span className="font-normal text-gray-500">optional · up to 10 MB</span>
                  <input
                    id="destination-image"
                    className="input-field mt-1"
                    type="file"
                    accept="image/jpeg,image/png,image/webp,image/gif"
                    onChange={event => setDestinationImageFile(event.target.files?.[0] ?? null)}
                  />
                </label>
                {destinationImagePreview && (
                  <img
                    className="h-40 w-full rounded-lg border border-gray-200 object-cover sm:col-span-2"
                    src={destinationImagePreview}
                    alt={`Preview of ${destinationName.trim() || 'destination'} image`}
                  />
                )}
              </div>
              <div className="flex justify-end gap-2">
                <button
                  type="button"
                  className="btn-secondary"
                  onClick={() => {
                    setShowDestinationForm(false);
                    setDestinationImageFile(null);
                  }}
                  disabled={destinationSaving}
                >
                  Cancel
                </button>
                <button type="submit" className="btn-primary" disabled={destinationSaving}>
                  {destinationSaving
                    ? (destinationImageFile ? 'Uploading image and saving…' : 'Saving destination…')
                    : 'Save destination'}
                </button>
              </div>
            </form>
          )}

          <form aria-label="Create tour package" className="space-y-4" onSubmit={handleCreatePackage}>
            <div className="grid gap-4 sm:grid-cols-2">
              <div className="sm:col-span-2">
                <div className="mb-1.5 flex items-center justify-between gap-3">
                  <label htmlFor="tour-package-destination" className="text-sm font-medium text-gray-700">Destination</label>
                  {canCreateDestinations && (
                    <button
                      type="button"
                      className="text-sm font-semibold text-brand-700 underline underline-offset-2 hover:text-brand-900"
                      aria-expanded={showDestinationForm}
                      aria-label={showDestinationForm ? 'Close destination form' : 'Add destination'}
                      onClick={() => {
                        setShowDestinationForm(value => !value);
                        setDestinationError(null);
                        setDestinationSuccess(null);
                      }}
                    >
                      {showDestinationForm ? 'Close' : 'Add destination'}
                    </button>
                  )}
                </div>
                <select
                  id="tour-package-destination"
                  className="input-field"
                  value={packageDraft.destinationId}
                  required
                  disabled={destinations.loading || destinationOptions.length === 0}
                  onChange={event => updatePackageDraft('destinationId', event.target.value)}
                >
                  <option value="">
                    {destinations.loading ? 'Loading destinations…' : 'Select a destination'}
                  </option>
                  {destinationOptions.map(destination => (
                    <option key={destination.id} value={destination.id}>
                      {destination.name}{destination.countryCode ? ` · ${destination.countryCode}` : ''}
                    </option>
                  ))}
                </select>
                {destinations.error && <p role="alert" className="mt-1 text-sm text-red-700">Destinations could not be loaded: {destinations.error}</p>}
                {!destinations.loading && !destinations.error && destinationOptions.length === 0 && (
                  <p className="mt-1 text-sm text-gray-600">
                    {canCreateDestinations
                      ? 'Add a destination before saving this package.'
                      : 'An administrator must add an active destination before you can create a package.'}
                  </p>
                )}
              </div>
              <label className="block text-sm font-medium text-gray-700">
                Package name
                <input
                  className="input-field mt-1"
                  value={packageDraft.name}
                  maxLength={160}
                  required
                  onChange={event => updatePackageDraft('name', event.target.value)}
                />
              </label>
              <label className="block text-sm font-medium text-gray-700">
                Package code
                <input
                  className="input-field mt-1"
                  value={packageDraft.code}
                  maxLength={40}
                  required
                  autoCapitalize="characters"
                  onChange={event => updatePackageDraft('code', event.target.value)}
                />
              </label>
              <label className="block text-sm font-medium text-gray-700">
                Duration (days)
                <input
                  className="input-field mt-1"
                  type="number"
                  min={1}
                  step={1}
                  required
                  value={packageDraft.durationDays}
                  onChange={event => updatePackageDraft('durationDays', event.target.value)}
                />
              </label>
              <label className="block text-sm font-medium text-gray-700">
                Currency code
                <input
                  className="input-field mt-1 uppercase"
                  value={packageDraft.currencyCode}
                  minLength={3}
                  maxLength={3}
                  pattern="[A-Za-z]{3}"
                  placeholder="USD"
                  required
                  onChange={event => updatePackageDraft('currencyCode', event.target.value)}
                />
              </label>
              <label className="block text-sm font-medium text-gray-700 sm:col-span-2">
                Description <span className="font-normal text-gray-500">optional</span>
                <textarea
                  className="input-field mt-1 min-h-24"
                  value={packageDraft.description}
                  onChange={event => updatePackageDraft('description', event.target.value)}
                />
              </label>
            </div>
            <IncentiveEligibilityFields targetType="TourismPackage" value={packageIncentiveSelection}
              onChange={setPackageIncentiveSelection} />
            <div className="flex flex-wrap justify-end gap-2">
              <button type="button" className="btn-secondary" onClick={() => setShowPackageForm(false)} disabled={packageSaving}>Cancel</button>
              <button type="submit" className="btn-primary" disabled={packageSaving || destinations.loading || destinationOptions.length === 0}>
                {packageSaving ? 'Saving package…' : 'Save draft package'}
              </button>
            </div>
          </form>
        </div>
      )}

      {canListPackages && (
        <div className="space-y-3">
          {packages.error && <ErrorBanner error={packages.error} onRetry={() => void packages.refresh()} />}
          {packages.loading && <LoadingSpinner message="Loading tour packages…" />}
          {!packages.loading && !packages.error && packages.data?.length === 0 && (
            <div className="card">
              <EmptyState
                icon={<Compass size={36} className="text-gray-400" aria-hidden="true" />}
                title="No tour packages yet"
                description={canCreatePackages
                  ? 'Create a draft package to start your tenant tour catalog.'
                  : 'Packages created for this tenant will appear here.'}
              />
            </div>
          )}
          {packages.data && packages.data.length > 0 && (
            <div className="card overflow-hidden p-0">
              <div className="overflow-x-auto">
                <table className="w-full min-w-[42rem] divide-y divide-gray-200 text-left text-sm">
                  <thead className="bg-gray-50 text-xs font-semibold uppercase tracking-wide text-gray-600">
                    <tr>
                      <th scope="col" className="px-4 py-3">Package</th>
                      <th scope="col" className="px-4 py-3">Destination</th>
                      <th scope="col" className="px-4 py-3">Duration</th>
                      <th scope="col" className="px-4 py-3">Currency</th>
                      <th scope="col" className="px-4 py-3">Status</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-gray-100">
                    {packages.data.map(tourPackage => {
                      const destination = destinationOptions.find(item => item.id === tourPackage.destinationId);
                      return (
                        <tr key={tourPackage.id} className="align-top">
                          <td className="px-4 py-3">
                            <p className="font-semibold text-gray-900">{tourPackage.name}</p>
                            <p className="mt-0.5 text-xs text-gray-600">{tourPackage.code}</p>
                            {tourPackage.description && <p className="mt-1 max-w-prose text-xs text-gray-600">{tourPackage.description}</p>}
                          </td>
                          <td className="px-4 py-3 text-gray-700">{destination?.name ?? 'Destination unavailable'}</td>
                          <td className="px-4 py-3 text-gray-700">{tourPackage.durationDays} days</td>
                          <td className="px-4 py-3 text-gray-700">{tourPackage.currencyCode}</td>
                          <td className="px-4 py-3">
                            <span className="inline-flex rounded-md border border-gray-200 bg-gray-50 px-2 py-1 text-xs font-medium text-gray-700">
                              {tourPackage.status}
                            </span>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            </div>
          )}
        </div>
      )}
    </section>
  );
}
