import { useState, type FormEvent } from 'react';
import { CalendarDays, Plus, Save, Truck, UsersRound } from 'lucide-react';
import { EmptyState, ErrorBanner, LoadingSpinner } from '../../components/shared';
import { useApi } from '../../hooks/useApi';
import { useMyPermissions } from '../../hooks/useMyPermissions';
import {
  fleetApi,
  tourismApi,
  type TourismDepartureDto,
  type TourismResourceAssignmentDto,
} from '../../lib/services';

function formatDate(value: string) {
  return new Date(`${value}T00:00:00`).toLocaleDateString();
}

export function TourismFleetPanel() {
  const { canAccessAction } = useMyPermissions();
  const canListDepartures = canAccessAction('Tourism', 'ListDepartures');
  const canListVehicles = canAccessAction('Tourism', 'ListVehicles');
  const canListDrivers = canAccessAction('Tourism', 'ListDrivers');
  const canCreateVehicle = canAccessAction('Fleet', 'CreateVehicle', 'POST');
  const canCreateDriver = canAccessAction('Fleet', 'CreateDriver', 'POST');
  const canCreateDeparture = canAccessAction('Tourism', 'CreateDeparture', 'POST');
  const canListAssignments = canAccessAction('Tourism', 'ListResourceAssignments');
  const canAssignResources = canAccessAction('Tourism', 'AssignResource', 'POST');

  const departures = useApi(tourismApi.departures, [], canListDepartures);
  const canListFleetVehicles = canListVehicles || canAccessAction('Fleet', 'ListVehicles');
  const canListFleetDrivers = canListDrivers || canAccessAction('Fleet', 'ListDrivers');
  const packages = useApi(tourismApi.packages, [], canCreateDeparture);
  const driverStaff = useApi(tourismApi.fleetDriverStaff, [], canCreateDriver);
  const vehicles = useApi(
    canAccessAction('Fleet', 'ListVehicles') ? fleetApi.vehicles : tourismApi.vehicles,
    [], canListFleetVehicles);
  const drivers = useApi(
    canAccessAction('Fleet', 'ListDrivers') ? fleetApi.drivers : tourismApi.drivers,
    [], canListFleetDrivers);

  const [selectedDeparture, setSelectedDeparture] = useState<TourismDepartureDto | null>(null);
  const [assignments, setAssignments] = useState<TourismResourceAssignmentDto[] | null>(null);
  const [assignmentLoading, setAssignmentLoading] = useState(false);
  const [assignmentSaving, setAssignmentSaving] = useState<string | null>(null);
  const [assignmentError, setAssignmentError] = useState<string | null>(null);
  const [assignmentMessage, setAssignmentMessage] = useState<string | null>(null);
  const [driverId, setDriverId] = useState('');
  const [vehicleId, setVehicleId] = useState('');
  const [showVehicleForm, setShowVehicleForm] = useState(false);
  const [showDriverForm, setShowDriverForm] = useState(false);
  const [showDepartureForm, setShowDepartureForm] = useState(false);
  const [setupSaving, setSetupSaving] = useState(false);
  const [setupError, setSetupError] = useState<string | null>(null);
  const [setupMessage, setSetupMessage] = useState<string | null>(null);
  const [vehicleDraft, setVehicleDraft] = useState({ registration: '', make: '', model: '', type: 'Van', fuelType: 'Diesel', ownership: 'Owned', seatingCapacity: '12' });
  const [driverDraft, setDriverDraft] = useState({ staffMemberId: '', licenceClass: '', licenceNumber: '', licenceExpiresOn: '', qualifications: ['Van'] });
  const [departureDraft, setDepartureDraft] = useState({ packageId: '', startsOn: '', endsOn: '', minimumTravelers: '1', capacity: '12', currencyCode: 'USD', pricePerTraveler: '0', costBudget: '0' });

  if (!canListDepartures && !canListFleetVehicles && !canListFleetDrivers
      && !canCreateVehicle && !canCreateDriver && !canCreateDeparture) return null;

  const activeDrivers = (drivers.data ?? []).filter(driver =>
    driver.status === 'Active'
    && driver.staffMemberId !== null
    && driver.staffMemberIsActive
    && selectedDeparture !== null
    && driver.licenceExpiresOn >= selectedDeparture.endsOn);
  const eligibleVehicles = (vehicles.data ?? []).filter(vehicle =>
    vehicle.status === 'Active'
    && vehicle.seatingCapacity !== null
    && selectedDeparture !== null
    && vehicle.seatingCapacity >= selectedDeparture.capacity);
  const driverAssignment = assignments?.find(assignment => assignment.resourceRole === 'Driver');
  const vehicleAssignment = assignments?.find(assignment => assignment.resourceRole === 'Vehicle');
  const canEditDeparture = selectedDeparture !== null
    && ['Draft', 'Open'].includes(selectedDeparture.status)
    && canAssignResources;
  const activePackages = (packages.data ?? []).filter(item => item.status === 'Published');

  const createVehicle = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setSetupSaving(true);
    setSetupError(null);
    setSetupMessage(null);
    try {
      await fleetApi.createVehicle({
        idempotencyKey: crypto.randomUUID(), homeVenueId: null,
        registration: vehicleDraft.registration.trim(), vin: null,
        make: vehicleDraft.make.trim(), model: vehicleDraft.model.trim(), modelYear: null,
        type: vehicleDraft.type, fuelType: vehicleDraft.fuelType, ownership: vehicleDraft.ownership,
        seatingCapacity: vehicleDraft.seatingCapacity ? Number(vehicleDraft.seatingCapacity) : null,
        loadCapacityKg: null, tankCapacityLitres: null, acquisitionCost: null, acquiredOn: null,
        fixedAssetId: null, telematicsDeviceId: null, costCentreCode: null,
      });
      setVehicleDraft({ registration: '', make: '', model: '', type: 'Van', fuelType: 'Diesel', ownership: 'Owned', seatingCapacity: '12' });
      setShowVehicleForm(false);
      setSetupMessage('Vehicle registered and available for eligible departures.');
      await vehicles.refresh();
    } catch (reason: unknown) {
      setSetupError(reason instanceof Error ? reason.message : 'Vehicle could not be registered.');
    } finally {
      setSetupSaving(false);
    }
  };

  const createDriver = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!driverDraft.staffMemberId) {
      setSetupError('Select an active staff member for this driver.');
      return;
    }
    if (driverDraft.qualifications.length === 0) {
      setSetupError('Choose at least one vehicle qualification.');
      return;
    }
    setSetupSaving(true);
    setSetupError(null);
    setSetupMessage(null);
    try {
      await fleetApi.createDriver({
        idempotencyKey: crypto.randomUUID(), staffMemberId: driverDraft.staffMemberId,
        externalName: null,
        externalContractorReference: null,
        licenceClass: driverDraft.licenceClass.trim(), licenceNumber: driverDraft.licenceNumber.trim(),
        licenceExpiresOn: driverDraft.licenceExpiresOn, endorsements: [],
        vehicleQualifications: driverDraft.qualifications,
      });
      setDriverDraft({ staffMemberId: '', licenceClass: '', licenceNumber: '', licenceExpiresOn: '', qualifications: ['Van'] });
      setShowDriverForm(false);
      setSetupMessage('Driver registered and available for eligible departures.');
      await drivers.refresh();
    } catch (reason: unknown) {
      setSetupError(reason instanceof Error ? reason.message : 'Driver could not be registered.');
    } finally {
      setSetupSaving(false);
    }
  };

  const createDeparture = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const selectedPackage = activePackages.find(item => item.id === departureDraft.packageId);
    if (!selectedPackage) {
      setSetupError('Select a published package before scheduling a departure.');
      return;
    }
    setSetupSaving(true);
    setSetupError(null);
    setSetupMessage(null);
    try {
      await tourismApi.createDeparture({
        packageId: selectedPackage.id,
        startsOn: departureDraft.startsOn,
        endsOn: departureDraft.endsOn,
        minimumTravelers: Number(departureDraft.minimumTravelers),
        capacity: Number(departureDraft.capacity),
        currencyCode: departureDraft.currencyCode.trim().toUpperCase(),
        pricePerTraveler: Number(departureDraft.pricePerTraveler),
        costBudget: Number(departureDraft.costBudget),
      });
      setShowDepartureForm(false);
      setSetupMessage('Departure scheduled as a draft.');
      await departures.refresh();
    } catch (reason: unknown) {
      setSetupError(reason instanceof Error ? reason.message : 'Departure could not be scheduled.');
    } finally {
      setSetupSaving(false);
    }
  };

  const openAssignments = async (departure: TourismDepartureDto) => {
    setSelectedDeparture(departure);
    setAssignments(null);
    setAssignmentError(null);
    setAssignmentMessage(null);
    setDriverId('');
    setVehicleId('');
    if (!canListAssignments) return;

    setAssignmentLoading(true);
    try {
      const result = await tourismApi.resourceAssignments(departure.id);
      setAssignments(result);
      setDriverId(result.find(item => item.resourceRole === 'Driver')?.fleetDriverId ?? '');
      setVehicleId(result.find(item => item.resourceRole === 'Vehicle')?.fleetVehicleId ?? '');
    } catch (reason: unknown) {
      setAssignmentError(reason instanceof Error ? reason.message : 'Departure resources could not be loaded.');
    } finally {
      setAssignmentLoading(false);
    }
  };

  const saveAssignment = async (role: 'Driver' | 'Vehicle') => {
    if (!selectedDeparture) return;
    const selectedId = role === 'Driver' ? driverId : vehicleId;
    if (!selectedId) {
      setAssignmentError(`Select an eligible ${role.toLowerCase()} before saving.`);
      return;
    }

    setAssignmentSaving(role);
    setAssignmentError(null);
    setAssignmentMessage(null);
    try {
      await tourismApi.assignResource(selectedDeparture.id, {
        resourceRole: role,
        staffMemberId: null,
        fleetDriverId: role === 'Driver' ? selectedId : null,
        fleetVehicleId: role === 'Vehicle' ? selectedId : null,
      });
      setAssignmentMessage(`${role} assigned to ${selectedDeparture.packageName}.`);
      setAssignments(await tourismApi.resourceAssignments(selectedDeparture.id));
    } catch (reason: unknown) {
      setAssignmentError(reason instanceof Error ? reason.message : `The ${role.toLowerCase()} could not be assigned.`);
    } finally {
      setAssignmentSaving(null);
    }
  };

  const driverLabel = (id: string | null | undefined) => {
    if (!id) return 'Not assigned';
    const driver = drivers.data?.find(item => item.id === id);
    return driver?.staffMemberName ?? driver?.externalName ?? `Driver ${id.slice(0, 8)}`;
  };
  const vehicleLabel = (id: string | null | undefined) => {
    if (!id) return 'Not assigned';
    const vehicle = vehicles.data?.find(item => item.id === id);
    return vehicle ? `${vehicle.registration} · ${vehicle.make} ${vehicle.model}` : `Vehicle ${id.slice(0, 8)}`;
  };

  return (
    <section aria-labelledby="tourism-fleet-heading" className="space-y-5">
      <header>
        <h2 id="tourism-fleet-heading" className="text-xl font-semibold text-gray-950">Fleet and tour transport</h2>
        <p className="mt-1 max-w-prose text-sm text-gray-600">
          Review tenant vehicles and drivers, then allocate eligible transport to a scheduled departure.
        </p>
      </header>

      {setupError && <ErrorBanner error={setupError} />}
      {setupMessage && <p role="status" className="rounded-lg bg-green-50 px-3 py-2 text-sm text-green-800">{setupMessage}</p>}

      <div className="grid gap-6 xl:grid-cols-2">
        {(canListFleetVehicles || canCreateVehicle) && (
          <section aria-labelledby="tourism-vehicles-heading">
            <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
              <h3 id="tourism-vehicles-heading" className="flex items-center gap-2 text-base font-semibold text-gray-900">
                <Truck size={18} aria-hidden="true" /> Tenant vehicles
              </h3>
              {canCreateVehicle && <button type="button" className="text-sm font-semibold text-brand-700 underline" onClick={() => { setShowVehicleForm(value => !value); setSetupError(null); }}><Plus size={14} className="mr-1 inline" />{showVehicleForm ? 'Close' : 'Register vehicle'}</button>}
            </div>
            {showVehicleForm && (
              <form className="mb-3 space-y-3 rounded-lg border border-gray-200 bg-white p-4" onSubmit={createVehicle}>
                <div className="grid gap-3 sm:grid-cols-2">
                  <label className="text-sm font-medium text-gray-700">Registration
                    <input required maxLength={32} className="input-field mt-1" value={vehicleDraft.registration} onChange={event => setVehicleDraft(current => ({ ...current, registration: event.target.value }))} />
                  </label>
                  <label className="text-sm font-medium text-gray-700">Make
                    <input required className="input-field mt-1" value={vehicleDraft.make} onChange={event => setVehicleDraft(current => ({ ...current, make: event.target.value }))} />
                  </label>
                  <label className="text-sm font-medium text-gray-700">Model
                    <input required className="input-field mt-1" value={vehicleDraft.model} onChange={event => setVehicleDraft(current => ({ ...current, model: event.target.value }))} />
                  </label>
                  <label className="text-sm font-medium text-gray-700">Vehicle type
                    <select className="input-field mt-1" value={vehicleDraft.type} onChange={event => setVehicleDraft(current => ({ ...current, type: event.target.value }))}>
                      {['Shuttle', 'Van', 'Car', 'Truck', 'Motorbike', 'Other'].map(type => <option key={type}>{type}</option>)}
                    </select>
                  </label>
                  <label className="text-sm font-medium text-gray-700">Fuel type
                    <select className="input-field mt-1" value={vehicleDraft.fuelType} onChange={event => setVehicleDraft(current => ({ ...current, fuelType: event.target.value }))}>
                      {['Petrol', 'Diesel', 'Electric', 'Hybrid', 'Other'].map(fuel => <option key={fuel}>{fuel}</option>)}
                    </select>
                  </label>
                  <label className="text-sm font-medium text-gray-700">Ownership
                    <select className="input-field mt-1" value={vehicleDraft.ownership} onChange={event => setVehicleDraft(current => ({ ...current, ownership: event.target.value }))}>
                      {['Owned', 'Leased', 'Rented', 'ThirdParty'].map(ownership => <option key={ownership}>{ownership}</option>)}
                    </select>
                  </label>
                  <label className="text-sm font-medium text-gray-700">Seats
                    <input type="number" min="1" step="1" className="input-field mt-1" value={vehicleDraft.seatingCapacity} onChange={event => setVehicleDraft(current => ({ ...current, seatingCapacity: event.target.value }))} />
                  </label>
                </div>
                <div className="flex justify-end"><button type="submit" disabled={setupSaving} className="btn-primary"><Save size={14} className="mr-1 inline" />{setupSaving ? 'Saving…' : 'Save vehicle'}</button></div>
              </form>
            )}
            {vehicles.error && <ErrorBanner error={vehicles.error} onRetry={() => void vehicles.refresh()} />}
            {vehicles.loading && <LoadingSpinner message="Loading vehicles…" />}
            {!vehicles.loading && !vehicles.error && (vehicles.data?.length ?? 0) === 0 && (
              <p className="text-sm text-gray-600">No fleet vehicles are registered for this tenant. {canCreateVehicle ? 'Register one using the button above.' : 'Ask a Tourism Fleet Manager to register a vehicle.'}</p>
            )}
            {(vehicles.data?.length ?? 0) > 0 && (
              <div className="overflow-x-auto rounded-lg border border-gray-200">
                <table className="w-full min-w-[28rem] divide-y divide-gray-200 text-left text-sm">
                  <thead className="bg-gray-50 text-xs font-semibold uppercase tracking-wide text-gray-600">
                    <tr>
                      <th scope="col" className="px-3 py-2">Vehicle</th>
                      <th scope="col" className="px-3 py-2">Type</th>
                      <th scope="col" className="px-3 py-2">Seats</th>
                      <th scope="col" className="px-3 py-2">Status</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-gray-100">
                    {vehicles.data?.map(vehicle => (
                      <tr key={vehicle.id}>
                        <td className="px-3 py-2">
                          <span className="font-medium text-gray-900">{vehicle.registration}</span>
                          <span className="block text-xs text-gray-600">{vehicle.make} {vehicle.model}</span>
                        </td>
                        <td className="px-3 py-2 text-gray-700">{vehicle.type}</td>
                        <td className="px-3 py-2 text-gray-700">{vehicle.seatingCapacity ?? '—'}</td>
                        <td className="px-3 py-2 text-gray-700">{vehicle.status}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </section>
        )}

        {(canListFleetDrivers || canCreateDriver) && (
          <section aria-labelledby="tourism-drivers-heading">
            <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
              <h3 id="tourism-drivers-heading" className="flex items-center gap-2 text-base font-semibold text-gray-900">
                <UsersRound size={18} aria-hidden="true" /> Tenant drivers
              </h3>
              {canCreateDriver && <button type="button" className="text-sm font-semibold text-brand-700 underline" onClick={() => { setShowDriverForm(value => !value); setSetupError(null); }}><Plus size={14} className="mr-1 inline" />{showDriverForm ? 'Close' : 'Add driver'}</button>}
            </div>
            {showDriverForm && (
              <form className="mb-3 space-y-3 rounded-lg border border-gray-200 bg-white p-4" onSubmit={createDriver}>
                <div className="grid gap-3 sm:grid-cols-2">
                  <label className="text-sm font-medium text-gray-700 sm:col-span-2">Active staff member
                    <select required className="input-field mt-1" value={driverDraft.staffMemberId} onChange={event => setDriverDraft(current => ({ ...current, staffMemberId: event.target.value }))}>
                      <option value="">{driverStaff.loading ? 'Loading staff…' : 'Select active staff'}</option>
                      {(driverStaff.data ?? []).map(staff => <option key={staff.id} value={staff.id}>{staff.name}</option>)}
                    </select>
                    {driverStaff.error && <span className="mt-1 block text-xs text-red-700">Staff list could not be loaded: {driverStaff.error}</span>}
                  </label>
                  <label className="text-sm font-medium text-gray-700">Licence class
                    <input required maxLength={80} className="input-field mt-1" value={driverDraft.licenceClass} onChange={event => setDriverDraft(current => ({ ...current, licenceClass: event.target.value }))} />
                  </label>
                  <label className="text-sm font-medium text-gray-700">Licence number
                    <input required maxLength={120} className="input-field mt-1" value={driverDraft.licenceNumber} onChange={event => setDriverDraft(current => ({ ...current, licenceNumber: event.target.value }))} />
                  </label>
                  <label className="text-sm font-medium text-gray-700">Licence expiry
                    <input required type="date" min={new Date().toISOString().slice(0, 10)} className="input-field mt-1" value={driverDraft.licenceExpiresOn} onChange={event => setDriverDraft(current => ({ ...current, licenceExpiresOn: event.target.value }))} />
                  </label>
                </div>
                <fieldset>
                  <legend className="text-sm font-medium text-gray-700">Vehicle qualifications</legend>
                  <div className="mt-2 flex flex-wrap gap-3">
                    {['Shuttle', 'Van', 'Car', 'Truck', 'Motorbike', 'Other'].map(type => (
                      <label key={type} className="flex items-center gap-1 text-sm text-gray-700">
                        <input type="checkbox" checked={driverDraft.qualifications.includes(type)} onChange={event => setDriverDraft(current => ({ ...current, qualifications: event.target.checked ? [...current.qualifications, type] : current.qualifications.filter(item => item !== type) }))} />{type}
                      </label>
                    ))}
                  </div>
                </fieldset>
                <p className="text-xs text-gray-500">Licence numbers are stored encrypted. Only active staff can be assigned to tourism departures.</p>
                <div className="flex justify-end"><button type="submit" disabled={setupSaving || driverStaff.loading || (driverStaff.data?.length ?? 0) === 0} className="btn-primary"><Save size={14} className="mr-1 inline" />{setupSaving ? 'Saving…' : 'Save driver'}</button></div>
              </form>
            )}
            {drivers.error && <ErrorBanner error={drivers.error} onRetry={() => void drivers.refresh()} />}
            {drivers.loading && <LoadingSpinner message="Loading drivers…" />}
            {!drivers.loading && !drivers.error && (drivers.data?.length ?? 0) === 0 && (
              <p className="text-sm text-gray-600">No fleet drivers are registered for this tenant. {canCreateDriver ? 'Add an active staff driver using the button above.' : 'Ask a Tourism Fleet Manager to register a driver.'}</p>
            )}
            {(drivers.data?.length ?? 0) > 0 && (
              <div className="overflow-x-auto rounded-lg border border-gray-200">
                <table className="w-full min-w-[28rem] divide-y divide-gray-200 text-left text-sm">
                  <thead className="bg-gray-50 text-xs font-semibold uppercase tracking-wide text-gray-600">
                    <tr>
                      <th scope="col" className="px-3 py-2">Driver</th>
                      <th scope="col" className="px-3 py-2">Licence class</th>
                      <th scope="col" className="px-3 py-2">Expires</th>
                      <th scope="col" className="px-3 py-2">Status</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-gray-100">
                    {drivers.data?.map(driver => (
                      <tr key={driver.id}>
                        <td className="px-3 py-2 font-medium text-gray-900">
                          {driver.staffMemberName ?? driver.externalName ?? 'Linked staff member'}
                        </td>
                        <td className="px-3 py-2 text-gray-700">{driver.licenceClass}</td>
                        <td className="px-3 py-2 text-gray-700">{formatDate(driver.licenceExpiresOn)}</td>
                        <td className="px-3 py-2 text-gray-700">{driver.status}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </section>
        )}
      </div>

      {canListDepartures && (
        <section aria-labelledby="tourism-departures-heading" className="space-y-3">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h3 id="tourism-departures-heading" className="flex items-center gap-2 text-base font-semibold text-gray-900">
              <CalendarDays size={18} aria-hidden="true" /> Scheduled departures
            </h3>
            {canCreateDeparture && <button type="button" className="text-sm font-semibold text-brand-700 underline" onClick={() => { setShowDepartureForm(value => !value); setSetupError(null); }}><Plus size={14} className="mr-1 inline" />{showDepartureForm ? 'Close' : 'Schedule departure'}</button>}
          </div>
          {showDepartureForm && (
            <form className="space-y-3 rounded-lg border border-gray-200 bg-white p-4" onSubmit={createDeparture}>
              <p className="text-sm text-gray-600">Choose a published package. The new departure starts as a draft.</p>
              <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
                <label className="text-sm font-medium text-gray-700 sm:col-span-2">Published package
                  <select required className="input-field mt-1" value={departureDraft.packageId} onChange={event => {
                    const item = activePackages.find(packageItem => packageItem.id === event.target.value);
                    setDepartureDraft(current => ({ ...current, packageId: event.target.value, currencyCode: item?.currencyCode ?? current.currencyCode }));
                  }}>
                    <option value="">{packages.loading ? 'Loading packages…' : 'Select a published package'}</option>
                    {activePackages.map(item => <option key={item.id} value={item.id}>{item.code} · {item.name}</option>)}
                  </select>
                </label>
                <label className="text-sm font-medium text-gray-700">Starts on
                  <input required type="date" className="input-field mt-1" value={departureDraft.startsOn} onChange={event => setDepartureDraft(current => ({ ...current, startsOn: event.target.value }))} />
                </label>
                <label className="text-sm font-medium text-gray-700">Ends on
                  <input required type="date" min={departureDraft.startsOn || undefined} className="input-field mt-1" value={departureDraft.endsOn} onChange={event => setDepartureDraft(current => ({ ...current, endsOn: event.target.value }))} />
                </label>
                <label className="text-sm font-medium text-gray-700">Capacity
                  <input required type="number" min="1" step="1" className="input-field mt-1" value={departureDraft.capacity} onChange={event => setDepartureDraft(current => ({ ...current, capacity: event.target.value }))} />
                </label>
                <label className="text-sm font-medium text-gray-700">Minimum travelers
                  <input required type="number" min="0" step="1" className="input-field mt-1" value={departureDraft.minimumTravelers} onChange={event => setDepartureDraft(current => ({ ...current, minimumTravelers: event.target.value }))} />
                </label>
                <label className="text-sm font-medium text-gray-700">Price per traveler
                  <input required type="number" min="0" step="0.01" className="input-field mt-1" value={departureDraft.pricePerTraveler} onChange={event => setDepartureDraft(current => ({ ...current, pricePerTraveler: event.target.value }))} />
                </label>
                <label className="text-sm font-medium text-gray-700">Cost budget
                  <input required type="number" min="0" step="0.01" className="input-field mt-1" value={departureDraft.costBudget} onChange={event => setDepartureDraft(current => ({ ...current, costBudget: event.target.value }))} />
                </label>
                <label className="text-sm font-medium text-gray-700">Currency
                  <input required minLength={3} maxLength={3} pattern="[A-Za-z]{3}" className="input-field mt-1 uppercase" value={departureDraft.currencyCode} onChange={event => setDepartureDraft(current => ({ ...current, currencyCode: event.target.value }))} />
                </label>
              </div>
              {packages.error && <p role="alert" className="text-sm text-red-700">Packages could not be loaded: {packages.error}</p>}
              {!packages.loading && !packages.error && activePackages.length === 0 && <p className="text-sm text-amber-800">Publish a tourism package before scheduling a departure.</p>}
              <div className="flex justify-end"><button type="submit" disabled={setupSaving || packages.loading || activePackages.length === 0} className="btn-primary"><Save size={14} className="mr-1 inline" />{setupSaving ? 'Saving…' : 'Save draft departure'}</button></div>
            </form>
          )}
          {departures.error && <ErrorBanner error={departures.error} onRetry={() => void departures.refresh()} />}
          {departures.loading && <LoadingSpinner message="Loading scheduled departures…" />}
          {!departures.loading && !departures.error && (departures.data?.length ?? 0) === 0 && (
            <EmptyState
              title="No departures scheduled"
              description={canCreateDeparture
                ? 'Publish a package, then use Schedule departure above. You can allocate its driver and vehicle after creating it.'
                : 'Ask a Tourism Product Designer to schedule a departure before transport can be allocated.'}
            />
          )}
          {(departures.data?.length ?? 0) > 0 && (
            <div className="overflow-x-auto rounded-lg border border-gray-200">
              <table className="w-full min-w-[48rem] divide-y divide-gray-200 text-left text-sm">
                <thead className="bg-gray-50 text-xs font-semibold uppercase tracking-wide text-gray-600">
                  <tr>
                    <th scope="col" className="px-3 py-2">Package</th>
                    <th scope="col" className="px-3 py-2">Dates</th>
                    <th scope="col" className="px-3 py-2">Capacity</th>
                    <th scope="col" className="px-3 py-2">Status</th>
                    <th scope="col" className="px-3 py-2">Transport</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-gray-100">
                  {departures.data?.map(departure => (
                    <tr key={departure.id}>
                      <td className="px-3 py-3">
                        <span className="font-medium text-gray-900">{departure.packageName}</span>
                        <span className="block text-xs text-gray-600">{departure.packageCode}</span>
                      </td>
                      <td className="px-3 py-3 text-gray-700">
                        {formatDate(departure.startsOn)} – {formatDate(departure.endsOn)}
                      </td>
                      <td className="px-3 py-3 text-gray-700">{departure.reservedTravelers}/{departure.capacity}</td>
                      <td className="px-3 py-3 text-gray-700">{departure.status}</td>
                      <td className="px-3 py-3">
                        {canListAssignments && (
                          <button
                            type="button"
                            className="text-sm font-semibold text-brand-700 underline underline-offset-2 hover:text-brand-900"
                            aria-expanded={selectedDeparture?.id === departure.id}
                            aria-controls="tourism-resource-assignment"
                            onClick={() => void openAssignments(departure)}
                          >
                            {selectedDeparture?.id === departure.id ? 'Refresh transport' : 'Manage transport'}
                          </button>
                        )}
                        {!canListAssignments && <span className="text-gray-500">View only</span>}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>
      )}

      {selectedDeparture && canListAssignments && (
        <section id="tourism-resource-assignment" aria-labelledby="tourism-resource-heading" className="rounded-lg border border-gray-200 p-4">
          <div className="flex flex-wrap items-start justify-between gap-3">
            <div>
              <h3 id="tourism-resource-heading" className="text-base font-semibold text-gray-900">
                Transport for {selectedDeparture.packageName}
              </h3>
              <p className="mt-1 text-sm text-gray-600">
                {formatDate(selectedDeparture.startsOn)} – {formatDate(selectedDeparture.endsOn)} · {selectedDeparture.capacity} seats required
              </p>
            </div>
            <button type="button" className="btn-secondary text-sm" onClick={() => setSelectedDeparture(null)}>
              Close
            </button>
          </div>

          {assignmentError && <p role="alert" className="mt-3 rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-800">{assignmentError}</p>}
          {assignmentMessage && <p role="status" className="mt-3 rounded-lg border border-green-200 bg-green-50 p-3 text-sm text-green-800">{assignmentMessage}</p>}
          {assignmentLoading && <LoadingSpinner message="Loading current transport assignments…" />}
          {!assignmentLoading && assignments && (
            <div className="mt-4 grid gap-4 md:grid-cols-2">
              <div className="space-y-2">
                <label htmlFor="tourism-fleet-driver" className="block text-sm font-medium text-gray-700">Driver</label>
                <p className="text-xs text-gray-600">Current: {driverLabel(driverAssignment?.fleetDriverId)}</p>
                <select
                  id="tourism-fleet-driver"
                  className="input-field"
                  value={driverId}
                  disabled={!canEditDeparture || assignmentSaving !== null}
                  onChange={event => setDriverId(event.target.value)}
                >
                  <option value="">Select an eligible driver</option>
                  {activeDrivers.map(driver => (
                    <option key={driver.id} value={driver.id}>
                      {driver.staffMemberName ?? driver.externalName ?? 'Linked staff member'} · {driver.licenceClass}
                    </option>
                  ))}
                </select>
                {activeDrivers.length === 0 && (
                  <p className="text-xs text-gray-600">No active staff-linked driver is licensed through this departure.</p>
                )}
                <button
                  type="button"
                  className="btn-primary"
                  disabled={!canEditDeparture || !driverId || assignmentSaving !== null}
                  onClick={() => void saveAssignment('Driver')}
                >
                  {assignmentSaving === 'Driver' ? 'Saving driver…' : 'Save driver'}
                </button>
              </div>

              <div className="space-y-2">
                <label htmlFor="tourism-fleet-vehicle" className="block text-sm font-medium text-gray-700">Vehicle</label>
                <p className="text-xs text-gray-600">Current: {vehicleLabel(vehicleAssignment?.fleetVehicleId)}</p>
                <select
                  id="tourism-fleet-vehicle"
                  className="input-field"
                  value={vehicleId}
                  disabled={!canEditDeparture || assignmentSaving !== null}
                  onChange={event => setVehicleId(event.target.value)}
                >
                  <option value="">Select a vehicle with sufficient seating</option>
                  {eligibleVehicles.map(vehicle => (
                    <option key={vehicle.id} value={vehicle.id}>
                      {vehicle.registration} · {vehicle.make} {vehicle.model} · {vehicle.seatingCapacity} seats
                    </option>
                  ))}
                </select>
                {eligibleVehicles.length === 0 && (
                  <p className="text-xs text-gray-600">No active vehicle has enough seats for this departure.</p>
                )}
                <button
                  type="button"
                  className="btn-primary"
                  disabled={!canEditDeparture || !vehicleId || assignmentSaving !== null}
                  onClick={() => void saveAssignment('Vehicle')}
                >
                  {assignmentSaving === 'Vehicle' ? 'Saving vehicle…' : 'Save vehicle'}
                </button>
              </div>
            </div>
          )}
          {!canAssignResources && (
            <p className="mt-3 text-sm text-gray-600">You have view-only access to departure transport.</p>
          )}
          {canAssignResources && selectedDeparture && !['Draft', 'Open'].includes(selectedDeparture.status) && (
            <p className="mt-3 text-sm text-gray-600">Transport can only be changed before departure confirmation.</p>
          )}
        </section>
      )}
    </section>
  );
}
