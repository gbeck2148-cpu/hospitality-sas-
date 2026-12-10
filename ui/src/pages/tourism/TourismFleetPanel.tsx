import { useState } from 'react';
import { CalendarDays, Truck, UsersRound } from 'lucide-react';
import { EmptyState, ErrorBanner, LoadingSpinner } from '../../components/shared';
import { useApi } from '../../hooks/useApi';
import { useMyPermissions } from '../../hooks/useMyPermissions';
import {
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
  const canListAssignments = canAccessAction('Tourism', 'ListResourceAssignments');
  const canAssignResources = canAccessAction('Tourism', 'AssignResource', 'POST');

  const departures = useApi(tourismApi.departures, [], canListDepartures);
  const vehicles = useApi(tourismApi.vehicles, [], canListVehicles);
  const drivers = useApi(tourismApi.drivers, [], canListDrivers);

  const [selectedDeparture, setSelectedDeparture] = useState<TourismDepartureDto | null>(null);
  const [assignments, setAssignments] = useState<TourismResourceAssignmentDto[] | null>(null);
  const [assignmentLoading, setAssignmentLoading] = useState(false);
  const [assignmentSaving, setAssignmentSaving] = useState<string | null>(null);
  const [assignmentError, setAssignmentError] = useState<string | null>(null);
  const [assignmentMessage, setAssignmentMessage] = useState<string | null>(null);
  const [driverId, setDriverId] = useState('');
  const [vehicleId, setVehicleId] = useState('');

  if (!canListDepartures && !canListVehicles && !canListDrivers) return null;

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

      <div className="grid gap-6 xl:grid-cols-2">
        {canListVehicles && (
          <section aria-labelledby="tourism-vehicles-heading">
            <h3 id="tourism-vehicles-heading" className="mb-2 flex items-center gap-2 text-base font-semibold text-gray-900">
              <Truck size={18} aria-hidden="true" /> Tenant vehicles
            </h3>
            {vehicles.error && <ErrorBanner error={vehicles.error} onRetry={() => void vehicles.refresh()} />}
            {vehicles.loading && <LoadingSpinner message="Loading vehicles…" />}
            {!vehicles.loading && !vehicles.error && (vehicles.data?.length ?? 0) === 0 && (
              <p className="text-sm text-gray-600">No fleet vehicles are registered for this tenant.</p>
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

        {canListDrivers && (
          <section aria-labelledby="tourism-drivers-heading">
            <h3 id="tourism-drivers-heading" className="mb-2 flex items-center gap-2 text-base font-semibold text-gray-900">
              <UsersRound size={18} aria-hidden="true" /> Tenant drivers
            </h3>
            {drivers.error && <ErrorBanner error={drivers.error} onRetry={() => void drivers.refresh()} />}
            {drivers.loading && <LoadingSpinner message="Loading drivers…" />}
            {!drivers.loading && !drivers.error && (drivers.data?.length ?? 0) === 0 && (
              <p className="text-sm text-gray-600">No fleet drivers are registered for this tenant.</p>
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
          <h3 id="tourism-departures-heading" className="flex items-center gap-2 text-base font-semibold text-gray-900">
            <CalendarDays size={18} aria-hidden="true" /> Scheduled departures
          </h3>
          {departures.error && <ErrorBanner error={departures.error} onRetry={() => void departures.refresh()} />}
          {departures.loading && <LoadingSpinner message="Loading scheduled departures…" />}
          {!departures.loading && !departures.error && (departures.data?.length ?? 0) === 0 && (
            <EmptyState
              title="No departures scheduled"
              description="Create a published package departure before allocating its driver and vehicle."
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
