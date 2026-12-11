import { useEffect, useState } from 'react';
import { Save, ShieldCheck, Search, ChevronRight } from 'lucide-react';
import { useAuth } from '../../hooks/useAuth';
import { useApi } from '../../hooks/useApi';
import { authApi, staffApi, userAccessApi, type JobRoleOptionDto } from '../../lib/services';
import { ErrorBanner, LoadingSpinner } from '../../components/shared';
import { MultiSelectDropdown } from '../../components/shared/MultiSelectDropdown';
import { PaginationControls } from '../../components/shared/PaginationControls';
import { Modal } from '../venues/VenuesPage';
import { api } from '../../lib/api';
import { useMyPermissions } from '../../hooks/useMyPermissions';

type PermissionItem = {
  controller: string;
  action: string;
  httpMethod: string;
  defaultAllowed: boolean;
  overrideAllowed: boolean | null;
};

const BUILT_IN_JOB_ROLES: JobRoleOptionDto[] = [
  { roleKey: 'GeneralStaff', name: 'General staff', isCustom: false, isAssignable: true },
  { roleKey: 'FrontDesk', name: 'Front desk', isCustom: false, isAssignable: true },
  { roleKey: 'Housekeeping', name: 'Housekeeping', isCustom: false, isAssignable: true },
  { roleKey: 'Finance', name: 'Finance', isCustom: false, isAssignable: true },
  { roleKey: 'Auditor', name: 'Auditor', isCustom: false, isAssignable: true },
  { roleKey: 'PayrollHr', name: 'Payroll / HR', isCustom: false, isAssignable: true },
  { roleKey: 'RestaurantOperations', name: 'Restaurant operations', isCustom: false, isAssignable: true },
  { roleKey: 'KitchenManager', name: 'Kitchen manager', isCustom: false, isAssignable: true },
  { roleKey: 'KitchenStaff', name: 'Kitchen staff', isCustom: false, isAssignable: true },
  { roleKey: 'InventoryPurchasing', name: 'Inventory / purchasing', isCustom: false, isAssignable: true },
  { roleKey: 'Server', name: 'Server', isCustom: false, isAssignable: true },
  { roleKey: 'Host', name: 'Host', isCustom: false, isAssignable: true },
  { roleKey: 'Bartender', name: 'Bartender', isCustom: false, isAssignable: true },
  { roleKey: 'Cashier', name: 'Cashier', isCustom: false, isAssignable: true },
  { roleKey: 'FleetManager', name: 'Fleet manager', isCustom: false, isAssignable: true },
  { roleKey: 'VenueTransportCoordinator', name: 'Venue transport coordinator', isCustom: false, isAssignable: true },
  { roleKey: 'FleetDriver', name: 'Fleet driver', isCustom: false, isAssignable: true },
];

export function UserAccessPage() {
  const { user } = useAuth();
  const { canAccessAction } = useMyPermissions();
  const isOwner = user?.role === 'Owner';
  const canManageRoles = isOwner || canAccessAction('TenantJobRolePermissions', 'ListRoles');
  const canReadRolePermissions = isOwner || canAccessAction('TenantJobRolePermissions', 'Get');
  const canCreateRole = isOwner || canAccessAction('TenantJobRolePermissions', 'CreateRole', 'POST');
  const canRenameRole = isOwner || canAccessAction('TenantJobRolePermissions', 'RenameRole', 'PUT');
  const canDeleteRole = isOwner || canAccessAction('TenantJobRolePermissions', 'DeleteRole', 'DELETE');
  const canUpdatePermissions = isOwner || canAccessAction('TenantJobRolePermissions', 'Update', 'PUT');
  const canInviteUsers = isOwner || canAccessAction('Auth', 'InviteUser', 'POST');
  const canViewUsers = isOwner || canAccessAction('Auth', 'ListUsers');
  const { data: accounts, loading, error, refresh } = useApi(() => authApi.listUsers(), [], canViewUsers);
  const { data: staffProfiles, loading: staffProfilesLoading, error: staffProfilesError } = useApi(
    () => staffApi.listAll(),
    [],
    isOwner && canViewUsers,
  );
  const [activeTab, setActiveTab] = useState<'users' | 'permissions'>('users');
  const [selectedRoles, setSelectedRoles] = useState<Record<string, string[]>>({});
  const [selectedStaffLinks, setSelectedStaffLinks] = useState<Record<string, string>>({});
  const [savingId, setSavingId] = useState<string | null>(null);
  const [savingStaffLinkId, setSavingStaffLinkId] = useState<string | null>(null);
  const [message, setMessage] = useState<{ userId: string; text: string; success: boolean } | null>(null);
  const [permissionRole, setPermissionRole] = useState('');
  const [permissions, setPermissions] = useState<PermissionItem[]>([]);
  const [originalPermissions, setOriginalPermissions] = useState<PermissionItem[]>([]);
  const [permissionLoading, setPermissionLoading] = useState(false);
  const [permissionSaving, setPermissionSaving] = useState(false);
  const [permissionSearch, setPermissionSearch] = useState('');
  const [permissionMessage, setPermissionMessage] = useState('');
  const [roleOptions, setRoleOptions] = useState<JobRoleOptionDto[]>(BUILT_IN_JOB_ROLES);
  const [rolesError, setRolesError] = useState('');
  const [rolesLoading, setRolesLoading] = useState(false);
  const [newRoleName, setNewRoleName] = useState('');
  const [roleNameEdit, setRoleNameEdit] = useState('');
  const [roleSaving, setRoleSaving] = useState(false);
  const [inviteEmail, setInviteEmail] = useState('');
  const [inviteRoles, setInviteRoles] = useState<string[]>([]);
  const [inviteMessage, setInviteMessage] = useState('');
  const [inviting, setInviting] = useState(false);
  const [selectedAccount, setSelectedAccount] = useState<Awaited<ReturnType<typeof authApi.listUsers>>[number] | null>(null);
  const [accountSearch, setAccountSearch] = useState('');
  const [accountPage, setAccountPage] = useState(1);
  const [accountPageSize, setAccountPageSize] = useState(10);

  useEffect(() => {
    if (accounts) {
      setSelectedRoles(Object.fromEntries(accounts.map(account => [account.id, account.jobRoles])));
      setSelectedStaffLinks(Object.fromEntries(accounts.map(account => [account.id, account.staffMemberId ?? ''])));
    }
  }, [accounts]);

  useEffect(() => {
    if (!isOwner && canManageRoles && !canViewUsers) setActiveTab('permissions');
  }, [canManageRoles, canViewUsers, isOwner]);

  useEffect(() => {
    if (!canManageRoles && !(isOwner && canInviteUsers)) return;
    let cancelled = false;
    setRolesLoading(true);
    userAccessApi.roles()
      .then(roles => {
        if (cancelled) return;
        setRoleOptions(roles);
        setRolesError('');
        setPermissionRole(current => roles.some(role => role.roleKey === current)
          ? current
          : roles.find(role => role.isAssignable)?.roleKey ?? roles[0]?.roleKey ?? '');
      })
      .catch(loadError => {
        if (!cancelled) {
          setRoleOptions(BUILT_IN_JOB_ROLES);
          setRolesError(loadError instanceof Error ? loadError.message : 'Failed to load tenant roles.');
          setPermissionMessage(loadError instanceof Error ? loadError.message : 'Failed to load tenant roles.');
        }
      })
      .finally(() => {
        if (!cancelled) setRolesLoading(false);
      });
    return () => { cancelled = true; };
  }, [canManageRoles, canInviteUsers, isOwner]);

  useEffect(() => {
    setRoleNameEdit(roleOptions.find(role => role.roleKey === permissionRole)?.name ?? '');
  }, [permissionRole, roleOptions]);

  useEffect(() => {
    if (activeTab !== 'permissions' || !canManageRoles) return;
    if (!canReadRolePermissions) {
      setPermissionMessage('Your owner has not granted permission to view role permissions.');
      return;
    }
    let cancelled = false;
    setPermissionLoading(true);
    setPermissionMessage('');
    api.get<PermissionItem[]>(`/user-access/role-permissions/${permissionRole}`)
      .then(items => {
        if (cancelled) return;
        setPermissions(items);
        setOriginalPermissions(items);
      })
      .catch(loadError => {
        if (!cancelled) setPermissionMessage(loadError instanceof Error ? loadError.message : 'Failed to load permissions.');
      })
      .finally(() => {
        if (!cancelled) setPermissionLoading(false);
      });
    return () => { cancelled = true; };
  }, [activeTab, canManageRoles, canReadRolePermissions, permissionRole]);

  const inviteUser = async (event: React.FormEvent) => {
    event.preventDefault();
    setInviting(true);
    setInviteMessage('');
    try {
      if (isOwner && inviteRoles.length === 0) {
        setInviteMessage('Select at least one operational role for this user.');
        return;
      }
      const invitation = await authApi.inviteUser(inviteEmail);
      if (isOwner && inviteRoles.length > 0) {
        try {
          await authApi.updateJobRoles(invitation.id, inviteRoles);
        } catch (roleError) {
          if (canViewUsers) refresh();
          setInviteMessage(`Invitation sent, but the role assignment failed: ${roleError instanceof Error ? roleError.message : 'Please assign roles from the user list.'}`);
          return;
        }
      }
      setInviteEmail('');
      setInviteRoles([]);
      setInviteMessage('Invitation sent. The user can set a password from the email link.');
      if (canViewUsers) refresh();
    } catch (inviteError) {
      setInviteMessage(inviteError instanceof Error ? inviteError.message : 'Failed to invite user.');
    } finally {
      setInviting(false);
    }
  };

  const saveRoles = async (userId: string) => {
    const roles = selectedRoles[userId] ?? [];
    const account = accounts?.find(candidate => candidate.id === userId);
    if (account?.role === 'Staff' && roles.length === 0) {
      setMessage({ userId, text: 'Assign at least one role to a staff account.', success: false });
      return;
    }

    setSavingId(userId);
    setMessage(null);
    try {
      const result = await authApi.updateJobRoles(userId, roles);
      setSelectedRoles(current => ({ ...current, [userId]: result.jobRoles }));
      setMessage({ userId, text: 'Job roles saved. Server permissions apply immediately; the user should sign in again to refresh navigation.', success: true });
      refresh();
    } catch (saveError) {
      setMessage({
        userId,
        text: saveError instanceof Error ? saveError.message : 'Failed to save job roles.',
        success: false,
      });
    } finally {
      setSavingId(null);
    }
  };

  const saveStaffLink = async (userId: string) => {
    setSavingStaffLinkId(userId);
    setMessage(null);
    try {
      await authApi.linkStaffMember(userId, selectedStaffLinks[userId] || null);
      setMessage({
        userId,
        text: 'Staff profile link saved. The user must sign out and back in for the staff link to apply to their current session.',
        success: true,
      });
      await refresh();
    } catch (saveError) {
      setMessage({
        userId,
        text: saveError instanceof Error ? saveError.message : 'Failed to save staff profile link.',
        success: false,
      });
    } finally {
      setSavingStaffLinkId(null);
    }
  };

  const updatePermission = (key: string, allowed: boolean | null) => {
    setPermissions(current => current.map(item =>
      permissionKey(item) === key ? { ...item, overrideAllowed: allowed } : item));
  };

  const savePermissions = async () => {
    const originalByKey = new Map(originalPermissions.map(item => [permissionKey(item), item.overrideAllowed]));
    const changes = permissions
      .filter(item => originalByKey.get(permissionKey(item)) !== item.overrideAllowed)
      .map(item => ({
        controller: item.controller,
        action: item.action,
        httpMethod: item.httpMethod,
        allowed: item.overrideAllowed,
      }));
    if (!changes.length) return;

    setPermissionSaving(true);
    setPermissionMessage('');
    try {
      await api.put(`/user-access/role-permissions/${permissionRole}`, changes);
      const saved = permissions.map(item => ({ ...item }));
      setPermissions(saved);
      setOriginalPermissions(saved);
      setPermissionMessage('Role permissions saved and enforced immediately.');
    } catch (saveError) {
      setPermissionMessage(saveError instanceof Error ? saveError.message : 'Failed to save role permissions.');
    } finally {
      setPermissionSaving(false);
    }
  };

  const createRole = async (event: React.FormEvent) => {
    event.preventDefault();
    setRoleSaving(true);
    setPermissionMessage('');
    try {
      const created = await api.post<JobRoleOptionDto>('/user-access/role-permissions/roles', { name: newRoleName });
      setRoleOptions(current => [...current, created].sort((a, b) => a.name.localeCompare(b.name)));
      setPermissionRole(created.roleKey);
      setNewRoleName('');
    } catch (saveError) {
      setPermissionMessage(saveError instanceof Error ? saveError.message : 'Failed to create role.');
    } finally {
      setRoleSaving(false);
    }
  };

  const deleteRole = async (role: JobRoleOptionDto) => {
    if (!window.confirm(`Delete the "${role.name}" role? It must not be assigned to any user.`)) return;
    setPermissionMessage('');
    try {
      await api.delete(`/user-access/role-permissions/roles/${encodeURIComponent(role.roleKey)}`);
      setRoleOptions(current => current.filter(option => option.roleKey !== role.roleKey));
      setPermissionRole(current => current === role.roleKey
        ? roleOptions.find(option => option.roleKey !== role.roleKey)?.roleKey ?? ''
        : current);
      setPermissions([]);
      setOriginalPermissions([]);
    } catch (deleteError) {
      setPermissionMessage(deleteError instanceof Error ? deleteError.message : 'Failed to delete role.');
    }
  };

  const renameRole = async () => {
    const role = roleOptions.find(option => option.roleKey === permissionRole);
    if (!role?.isCustom || !roleNameEdit.trim()) return;
    setPermissionMessage('');
    try {
      await api.put(`/user-access/role-permissions/roles/${encodeURIComponent(role.roleKey)}`, { name: roleNameEdit });
      setRoleOptions(current => current.map(option => option.roleKey === role.roleKey ? { ...option, name: roleNameEdit.trim() } : option));
      setPermissionMessage('Role name updated.');
    } catch (saveError) {
      setPermissionMessage(saveError instanceof Error ? saveError.message : 'Failed to rename role.');
    }
  };

  if (!canManageRoles && !canInviteUsers) {
    return <div className="card p-6 text-sm text-gray-600">Your account is not permitted to manage tenant users or roles.</div>;
  }
  if (canViewUsers && loading) return <LoadingSpinner message="Loading user accounts..." />;
  if (canViewUsers && error) return <ErrorBanner error={error} onRetry={refresh} />;

  const filteredPermissions = permissions.filter(item =>
    `${item.controller} ${item.action} ${item.httpMethod}`.toLowerCase().includes(permissionSearch.toLowerCase()));
  const groupedPermissions = filteredPermissions.reduce<Record<string, PermissionItem[]>>((groups, item) => {
    (groups[item.controller] ??= []).push(item);
    return groups;
  }, {});
  const filteredAccounts = (accounts ?? []).filter(account =>
    `${account.email} ${account.role} ${account.jobRoles.join(' ')}`.toLowerCase().includes(accountSearch.toLowerCase()));
  const pagedAccounts = filteredAccounts.slice((accountPage - 1) * accountPageSize, accountPage * accountPageSize);

  return (
    <>
    <div className="w-full min-w-0 max-w-full space-y-6 overflow-x-hidden">
      <header>
        <p className="max-w-4xl text-sm text-gray-600 [overflow-wrap:anywhere]">
          Tenant accounts only. Owners control role assignments and permission grants. Staff invitations can be delegated by granting the InviteUser permission to a tenant role.
        </p>
      </header>

      {canInviteUsers && <form onSubmit={inviteUser} className="card grid min-w-0 grid-cols-1 items-end gap-3 sm:grid-cols-2 xl:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_auto]">
        <label className="block min-w-0 text-sm font-medium text-gray-700">
          Invite staff member
          <input
            type="email"
            required
            maxLength={254}
            autoComplete="email"
            value={inviteEmail}
            onChange={event => setInviteEmail(event.target.value)}
            placeholder="staff@example.com"
            className="input-field mt-1"
          />
        </label>
        {isOwner && <div className="min-w-0 space-y-1">
          {rolesLoading ? <p className="text-sm text-gray-500">Loading tenant roles…</p> : <MultiSelectDropdown
            label="Operational roles"
            options={roleOptions.filter(role => role.isAssignable).map(role => ({ value: role.roleKey, label: role.name }))}
            selected={inviteRoles}
            onChange={setInviteRoles}
            disabled={rolesLoading}
            emptyLabel="Select roles"
          />}
          {rolesError && <p role="alert" className="text-xs text-amber-700">Custom tenant roles could not be loaded; built-in operational roles are available. {rolesError}</p>}
        </div>}
        <button type="submit" disabled={inviting || !inviteEmail.trim() || rolesLoading || (isOwner && !roleOptions.some(role => role.isAssignable))} className="btn-primary w-full sm:col-span-2 xl:col-span-1 xl:w-auto">
          {inviting ? 'Sending invite...' : 'Send invitation'}
        </button>
        {inviteMessage && <p role="status" className="min-w-0 text-sm text-gray-600 [overflow-wrap:anywhere] sm:col-span-2 xl:col-span-3">{inviteMessage}</p>}
      </form>}

      {(canManageRoles || canViewUsers) && <div className="workspace-tabs" role="tablist" aria-label="User access sections">
        {canViewUsers && <button id="user-access-tab-users" type="button" role="tab" aria-selected={activeTab === 'users'} aria-controls="user-access-tabpanel" tabIndex={activeTab === 'users' ? 0 : -1}
          onClick={() => setActiveTab('users')} onKeyDown={event => {
            if (canManageRoles && (event.key === 'ArrowRight' || event.key === 'ArrowLeft')) { event.preventDefault(); setActiveTab('permissions'); document.getElementById('user-access-tab-permissions')?.focus(); }
          }} className="workspace-tab">
          User roles
        </button>}
        {canManageRoles && <button id="user-access-tab-permissions" type="button" role="tab" aria-selected={activeTab === 'permissions'} aria-controls="user-access-tabpanel" tabIndex={activeTab === 'permissions' ? 0 : -1}
          onClick={() => setActiveTab('permissions')} onKeyDown={event => {
            if (canViewUsers && (event.key === 'ArrowRight' || event.key === 'ArrowLeft')) { event.preventDefault(); setActiveTab('users'); document.getElementById('user-access-tab-users')?.focus(); }
          }} className="workspace-tab">
          Roles & permissions
        </button>}
      </div>}

      {(canManageRoles || canViewUsers) && <div id="user-access-tabpanel" role="tabpanel" aria-labelledby={`user-access-tab-${activeTab}`} tabIndex={0} className="min-w-0">
      {activeTab === 'users' && canViewUsers && <>
      <section className="card overflow-hidden">
        <div className="flex flex-wrap items-center justify-between gap-3 border-b border-gray-100 p-4">
          <div><h3 className="font-semibold text-gray-900">Tenant users</h3><p className="text-xs text-gray-500">Select a user to review access and edit role or staff links.</p></div>
          <label className="relative block w-full sm:max-w-xs">
            <Search size={16} className="absolute left-3 top-1/2 -translate-y-1/2 text-gray-400" />
            <input value={accountSearch} onChange={event => { setAccountSearch(event.target.value); setAccountPage(1); }} className="input-field pl-9" placeholder="Search email or role" aria-label="Search tenant users" />
          </label>
        </div>
        {filteredAccounts.length === 0 ? <div className="p-6 text-sm text-gray-600">{accounts?.length ? 'No users match this search.' : 'No tenant user accounts have been created yet.'}</div> : (
          <>
            <ul className="divide-y divide-gray-100">
              {pagedAccounts.map(account => {
                const selected = selectedRoles[account.id] ?? account.jobRoles;
                const linked = staffProfiles?.find(profile => profile.id === (selectedStaffLinks[account.id] ?? account.staffMemberId));
                return <li key={account.id}>
                  <button type="button" onClick={() => setSelectedAccount(account)} className="flex w-full flex-wrap items-center gap-3 px-4 py-3 text-left hover:bg-gray-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-brand-500">
                    <span className="flex h-9 w-9 shrink-0 items-center justify-center overflow-hidden rounded-full bg-brand-50 text-sm font-semibold text-brand-700">
                      {account.profilePhotoUrl ? <img src={account.profilePhotoUrl} alt="" className="h-full w-full object-cover" /> : account.email[0]?.toUpperCase()}
                    </span>
                    <span className="min-w-48 flex-1">
                      <span className="flex items-center gap-2 font-medium text-gray-900"><ShieldCheck size={15} className="shrink-0 text-brand-600" />{account.email}</span>
                      <span className="mt-0.5 block text-xs text-gray-500">{account.role} account · {account.isActive ? 'Active' : 'Inactive'}{linked ? ` · ${linked.firstName} ${linked.lastName}` : ''}</span>
                    </span>
                    <span className="flex max-w-xl flex-wrap gap-1.5">
                      {selected.length ? selected.slice(0, 3).map(roleKey => <span key={roleKey} className="rounded-full bg-gray-100 px-2 py-1 text-xs text-gray-700">{roleOptions.find(role => role.roleKey === roleKey)?.name ?? roleKey}</span>) : <span className="text-xs text-gray-500">No roles</span>}
                      {selected.length > 3 && <span className="rounded-full bg-gray-100 px-2 py-1 text-xs text-gray-600">+{selected.length - 3}</span>}
                    </span>
                    <ChevronRight size={18} className="ml-auto shrink-0 text-gray-400" />
                  </button>
                </li>;
              })}
            </ul>
            <PaginationControls page={accountPage} pageSize={accountPageSize} total={filteredAccounts.length}
              onPageChange={setAccountPage} onPageSizeChange={size => { setAccountPageSize(size); setAccountPage(1); }} />
          </>
        )}
      </section>
      </>}

      {activeTab === 'permissions' && canManageRoles && (
        <section className="card min-w-0 space-y-4 overflow-hidden p-5">
          <div className="flex flex-col gap-3 md:flex-row md:items-end md:justify-between">
            {canCreateRole && <form onSubmit={createRole} className="flex min-w-0 flex-1 flex-wrap items-end gap-2">
              <label className="block min-w-0 flex-1 text-sm font-medium text-gray-700">
                Create tenant role
                <input required maxLength={80} value={newRoleName} onChange={event => setNewRoleName(event.target.value)} placeholder="e.g. Night Auditor" className="mt-1 block w-full rounded-md border-gray-300 text-sm" />
              </label>
              <button type="submit" disabled={roleSaving || !newRoleName.trim()} className="btn-secondary shrink-0">
                {roleSaving ? 'Creating...' : 'Add role'}
              </button>
            </form>}
            {roleOptions.find(role => role.roleKey === permissionRole)?.isCustom && (
              <div className="flex min-w-0 flex-wrap items-end gap-2">
                <label className="block min-w-0 flex-1 text-sm font-medium text-gray-700">
                  Selected role name
                  <input value={roleNameEdit} onChange={event => setRoleNameEdit(event.target.value)} maxLength={80} className="mt-1 block w-full rounded-md border-gray-300 text-sm" />
                </label>
                {canRenameRole && <button type="button" onClick={renameRole} disabled={!roleNameEdit.trim()} className="btn-secondary">Rename</button>}
                {canDeleteRole && <button type="button" onClick={() => {
                  const role = roleOptions.find(option => option.roleKey === permissionRole);
                  if (role) void deleteRole(role);
                }} className="text-sm font-medium text-red-600 hover:text-red-700">Delete</button>}
              </div>
            )}
          </div>
          <div className="flex flex-col gap-3 md:flex-row md:items-end md:justify-between">
            <div className="grid min-w-0 flex-1 gap-3 sm:grid-cols-2">
              <label className="block min-w-0 text-sm font-medium text-gray-700">
                Operational role
                <select value={permissionRole} onChange={event => setPermissionRole(event.target.value)} className="mt-1 block w-full rounded-md border-gray-300 text-sm">
                  {roleOptions.map(role => <option key={role.roleKey} value={role.roleKey}>{role.name}</option>)}
                </select>
              </label>
              <label className="block min-w-0 text-sm font-medium text-gray-700">
                Filter actions
                <input value={permissionSearch} onChange={event => setPermissionSearch(event.target.value)} placeholder="Controller, action, or method" className="mt-1 block w-full rounded-md border-gray-300 text-sm" />
              </label>
            </div>
            <button type="button" onClick={savePermissions} disabled={!canUpdatePermissions || !canReadRolePermissions || permissionLoading || permissionSaving || !permissions.some(item => originalPermissions.find(original => permissionKey(original) === permissionKey(item))?.overrideAllowed !== item.overrideAllowed)} className="btn-primary shrink-0">
              <Save size={15} className="mr-2" />
              {permissionSaving ? 'Saving...' : 'Save permissions'}
            </button>
          </div>

          <p className="text-xs text-gray-500 [overflow-wrap:anywhere]">
            “Default” follows the built-in role baseline. Set Allow or Deny to override it for this tenant; Reset returns to the baseline. Custom roles and Manager access default to deny, explicit denies win across assigned roles, Owner access cannot be removed, and endpoint-specific restrictions still apply.
          </p>
          {isOwner && <p className="text-xs text-gray-500 [overflow-wrap:anywhere]">
            To delegate role administration, allow the needed TenantJobRolePermissions actions for Manager. To let selected staff send invitations, allow Auth → InviteUser on a role and assign that role to them.
          </p>}

          {permissionMessage && <div role="status" className={`rounded-md p-3 text-sm ${permissionMessage.includes('saved') ? 'bg-green-50 text-green-800' : 'bg-red-50 text-red-700'}`}>{permissionMessage}</div>}
          {permissionLoading ? <LoadingSpinner message="Loading role permissions..." /> : (
            <div className="space-y-5">
              {Object.entries(groupedPermissions).map(([controller, items]) => (
                <details key={`${controller}-${permissionSearch.trim() ? 'filtered' : 'all'}`} open={!!permissionSearch.trim()} className="overflow-hidden rounded-lg border border-gray-200 bg-white">
                  <summary className="flex cursor-pointer flex-wrap items-center justify-between gap-2 bg-gray-50 px-4 py-3 text-sm font-semibold text-gray-800">
                    <span>{controller}</span>
                    <span className="text-xs font-normal text-gray-500">{items.length} actions · {items.filter(item => item.overrideAllowed ?? item.defaultAllowed).length} allowed</span>
                  </summary>
                  <div className="overflow-x-auto rounded-md border border-gray-200">
                    <table className="min-w-full divide-y divide-gray-200 text-sm">
                      <thead className="bg-gray-50 text-left text-xs uppercase text-gray-500">
                        <tr>
                          <th className="px-3 py-2">Action</th>
                          <th className="px-3 py-2">Method</th>
                          <th className="px-3 py-2">Effective access</th>
                          <th className="px-3 py-2">Configuration</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-gray-100 bg-white">
                        {items.map(item => {
                          const key = permissionKey(item);
                          const effectiveAllowed = item.overrideAllowed ?? item.defaultAllowed;
                          return (
                            <tr key={key}>
                              <td className="px-3 py-2 font-medium text-gray-800">{item.action}</td>
                              <td className="px-3 py-2 text-gray-500">{item.httpMethod}</td>
                              <td className="px-3 py-2">
                                <span className={`rounded-full px-2 py-0.5 text-xs ${effectiveAllowed ? 'bg-green-50 text-green-700' : 'bg-gray-100 text-gray-600'}`}>
                                  {effectiveAllowed ? 'Allowed' : 'Denied'}
                                </span>
                              </td>
                              <td className="px-3 py-2">
                                <div className="flex items-center gap-2">
                                  <select aria-label={`Permission override for ${item.controller} ${item.action} ${item.httpMethod}`} value={item.overrideAllowed === null ? 'default' : item.overrideAllowed ? 'allow' : 'deny'} onChange={event => updatePermission(key, event.target.value === 'default' ? null : event.target.value === 'allow')} className="rounded-md border-gray-300 text-xs">
                                    <option value="default">Default ({item.defaultAllowed ? 'allow' : 'deny'})</option>
                                    <option value="allow">Allow</option>
                                    <option value="deny">Deny</option>
                                  </select>
                                  {item.overrideAllowed !== null && <button type="button" onClick={() => updatePermission(key, null)} className="text-xs text-brand-700 hover:underline">Reset</button>}
                                </div>
                              </td>
                            </tr>
                          );
                        })}
                      </tbody>
                    </table>
                  </div>
                </details>
              ))}
              {filteredPermissions.length === 0 && <p className="py-5 text-sm text-gray-500">No matching API actions.</p>}
            </div>
          )}
        </section>
      )}
      </div>}
    </div>
      {selectedAccount && <Modal onClose={() => setSelectedAccount(null)} title={selectedAccount.email}>
        <div className="max-h-[75vh] space-y-5 overflow-y-auto pr-1">
          <div className="flex flex-wrap items-center gap-2 text-sm text-gray-600">
            <span className="rounded-full bg-gray-100 px-2.5 py-1">{selectedAccount.role} account</span>
            <span className={`rounded-full px-2.5 py-1 ${selectedAccount.isActive ? 'bg-green-50 text-green-700' : 'bg-gray-100 text-gray-600'}`}>{selectedAccount.isActive ? 'Active' : 'Inactive'}</span>
          </div>

          {isOwner && <section className="space-y-3">
            <div><h3 className="font-semibold text-gray-900">Application roles</h3><p className="mt-1 text-xs text-gray-500">Roles control application access. Permission profile only roles cannot be directly assigned.</p></div>
            <MultiSelectDropdown
              label="Assigned roles"
              options={roleOptions.map(role => ({ value: role.roleKey, label: `${role.name}${role.isAssignable ? '' : ' · permission profile only'}`, disabled: !role.isAssignable }))}
              selected={selectedRoles[selectedAccount.id] ?? selectedAccount.jobRoles}
              onChange={next => setSelectedRoles(current => ({ ...current, [selectedAccount.id]: next }))}
              disabled={!selectedAccount.isActive}
              emptyLabel="Select roles"
              maxHeightClass="max-h-64"
            />
            <div className="flex flex-wrap justify-end gap-2">
              <button type="button" className="btn-primary" onClick={() => void saveRoles(selectedAccount.id)} disabled={!selectedAccount.isActive || savingId === selectedAccount.id}>
                <Save size={15} className="mr-2" />{savingId === selectedAccount.id ? 'Saving…' : 'Save roles'}
              </button>
            </div>
          </section>}

          {isOwner && <section className="space-y-3 border-t border-gray-100 pt-4">
            <div><h3 className="font-semibold text-gray-900">Linked staff profile</h3><p className="mt-1 text-xs text-gray-500">Linking lets staff use their profile for shifts, HR, and venue operations.</p></div>
            <label className="block text-sm font-medium text-gray-700">
              Staff member
              <select className="input-field mt-1" value={selectedStaffLinks[selectedAccount.id] ?? selectedAccount.staffMemberId ?? ''}
                disabled={staffProfilesLoading || !!staffProfilesError || savingStaffLinkId === selectedAccount.id}
                onChange={event => setSelectedStaffLinks(current => ({ ...current, [selectedAccount.id]: event.target.value }))}>
                <option value="">Not linked</option>
                {(staffProfiles ?? []).filter(profile => !accounts?.some(other => other.id !== selectedAccount.id
                  && (selectedStaffLinks[other.id] ?? other.staffMemberId) === profile.id)).map(profile => (
                  <option key={profile.id} value={profile.id}>{profile.firstName} {profile.lastName}{profile.positionTitle ? ` · ${profile.positionTitle}` : ''}</option>
                ))}
              </select>
              {staffProfilesError && <span role="alert" className="mt-1 block text-xs text-red-700">{staffProfilesError}</span>}
            </label>
            <div className="flex justify-end">
              <button type="button" className="btn-secondary" disabled={staffProfilesLoading || !!staffProfilesError || savingStaffLinkId === selectedAccount.id
                || (selectedStaffLinks[selectedAccount.id] ?? selectedAccount.staffMemberId ?? '') === (selectedAccount.staffMemberId ?? '')}
                onClick={() => void saveStaffLink(selectedAccount.id)}>
                {savingStaffLinkId === selectedAccount.id ? 'Saving…' : 'Save staff link'}
              </button>
            </div>
          </section>}
          {message?.userId === selectedAccount.id && <p role="status" className={`rounded-md p-3 text-sm ${message.success ? 'bg-green-50 text-green-800' : 'bg-red-50 text-red-700'}`}>{message.text}</p>}
        </div>
      </Modal>}
    </>
  );
}

function permissionKey(permission: Pick<PermissionItem, 'controller' | 'action' | 'httpMethod'>) {
  return `${permission.controller}\u001f${permission.action}\u001f${permission.httpMethod}`;
}
