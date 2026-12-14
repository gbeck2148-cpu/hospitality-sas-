import 'dart:convert';

import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/mobile_image_upload.dart';
import '../ui/network_photo.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

class UserAccessScreen extends StatefulWidget {
  const UserAccessScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<UserAccessScreen> createState() => _UserAccessScreenState();
}

class _UserAccessScreenState extends State<UserAccessScreen> {
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _staff = [];
  List<Map<String, dynamic>> _jobRoles = [];
  List<Map<String, dynamic>> _permissionRows = [];
  List<Map<String, dynamic>> _originalPermissionRows = [];
  final Map<String, Set<String>> _selectedJobRoles = {};
  String _search = '';
  String _permissionSearch = '';
  String _permissionRole = '';
  String _activeTab = 'users';
  int _accountPage = 1;
  static const _accountPageSize = 10;
  bool _isOwner = false;
  bool _canViewUsers = false;
  bool _canInviteUsers = false;
  bool _canManageRoles = false;
  bool _canReadRolePermissions = false;
  bool _canUpdatePermissions = false;
  bool _canCreateRole = false;
  bool _canRenameRole = false;
  bool _canDeleteRole = false;
  bool _permissionLoading = false;
  bool _permissionSaving = false;
  bool _roleSaving = false;
  bool _inviting = false;
  bool _loading = true;
  String? _error;
  String? _permissionMessage;
  String? _busyId;
  final _newRoleName = TextEditingController();
  final _roleNameEdit = TextEditingController();

  List<Map<String, dynamic>> get _visibleUsers {
    final query = _search.trim().toLowerCase();
    if (query.isEmpty) return _users;
    return _users.where((user) {
      final roles = user['jobRoles'];
      final values = [
        _text(user, ['email']),
        _text(user, ['role']),
        if (roles is List) ...roles.whereType<String>(),
      ];
      return values.whereType<String>().any(
        (value) => value.toLowerCase().contains(query),
      );
    }).toList();
  }

  List<Map<String, dynamic>> get _pagedUsers {
    final start = (_accountPage - 1) * _accountPageSize;
    return _visibleUsers.skip(start).take(_accountPageSize).toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final values = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'auth/me',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'user-access/my-permissions',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      final identity = values[0];
      if (identity is! Map) {
        throw const FormatException('The account response is invalid.');
      }
      final isOwner = _text(identity, ['role']) == 'Owner';
      final permissions = (values[1] as List<Map<String, dynamic>>)
          .map(
            (permission) => _permissionKey(
              _text(permission, ['controller']) ?? '',
              _text(permission, ['action']) ?? '',
              _text(permission, ['httpMethod']) ?? '',
            ),
          )
          .toSet();
      bool can(String controller, String action, String method) =>
          isOwner ||
          permissions.contains(_permissionKey(controller, action, method));
      final canViewUsers = can('Auth', 'ListUsers', 'GET');
      final canInviteUsers = can('Auth', 'InviteUser', 'POST');
      final canManageRoles = can(
        'TenantJobRolePermissions',
        'ListRoles',
        'GET',
      );
      final canReadPermissions = can('TenantJobRolePermissions', 'Get', 'GET');
      final canUpdatePermissions = can(
        'TenantJobRolePermissions',
        'Update',
        'PUT',
      );
      final canCreateRole = can(
        'TenantJobRolePermissions',
        'CreateRole',
        'POST',
      );
      final canRenameRole = can(
        'TenantJobRolePermissions',
        'RenameRole',
        'PUT',
      );
      final canDeleteRole = can(
        'TenantJobRolePermissions',
        'DeleteRole',
        'DELETE',
      );
      final requests = <Future<dynamic>>[];
      int? usersIndex;
      int? staffIndex;
      int? rolesIndex;
      if (canViewUsers) {
        usersIndex = requests.length;
        requests.add(
          hospitalityApi.getRows(
            'auth/users',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
          ),
        );
      }
      if (isOwner && canViewUsers) {
        staffIndex = requests.length;
        requests.add(
          hospitalityApi.getRows(
            'staff-members?page=1&pageSize=100',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
          ),
        );
      }
      if (isOwner || canManageRoles) {
        rolesIndex = requests.length;
        requests.add(
          hospitalityApi.getRows(
            'user-access/role-permissions/roles',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
          ),
        );
      }
      final loaded = await Future.wait(requests);
      if (!mounted) return;
      final users = usersIndex == null
          ? <Map<String, dynamic>>[]
          : loaded[usersIndex] as List<Map<String, dynamic>>;
      final staff = staffIndex != null
          ? loaded[staffIndex] as List<Map<String, dynamic>>
          : <Map<String, dynamic>>[];
      final roles = rolesIndex != null
          ? loaded[rolesIndex] as List<Map<String, dynamic>>
          : <Map<String, dynamic>>[];
      final selectedRole =
          roles.any((role) => _text(role, ['roleKey']) == _permissionRole)
          ? _permissionRole
          : (roles.length == 1 ? (_text(roles.single, ['roleKey']) ?? '') : '');
      setState(() {
        _isOwner = isOwner;
        _canViewUsers = canViewUsers;
        _canInviteUsers = canInviteUsers;
        _canManageRoles = canManageRoles;
        _canReadRolePermissions = canReadPermissions;
        _canUpdatePermissions = canUpdatePermissions;
        _canCreateRole = canCreateRole;
        _canRenameRole = canRenameRole;
        _canDeleteRole = canDeleteRole;
        _activeTab = _activeTab == 'permissions' && canManageRoles
            ? 'permissions'
            : canViewUsers
            ? 'users'
            : 'permissions';
        _users = users;
        _accountPage = 1;
        _staff = staff;
        _jobRoles = roles;
        _permissionRole = selectedRole;
        final selected = roles.where(
          (role) => _text(role, ['roleKey']) == selectedRole,
        );
        _roleNameEdit.text = selected.isEmpty
            ? ''
            : (_text(selected.first, ['name']) ?? '');
        _selectedJobRoles
          ..clear()
          ..addEntries(
            users
                .map((user) {
                  final id = _text(user, ['id']) ?? '';
                  final assigned = user['jobRoles'];
                  return MapEntry(
                    id,
                    assigned is List
                        ? assigned.whereType<String>().toSet()
                        : <String>{},
                  );
                })
                .where((entry) => entry.key.isNotEmpty),
          );
        _loading = false;
      });
      if (_activeTab == 'permissions' && _canManageRoles) {
        await _loadRolePermissions(selectedRole);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _changeRole(Map<String, dynamic> user) async {
    if (!_isOwner || _busyId != null) return;
    final id = _text(user, ['id']);
    if (id == null) return;
    final currentRole = _text(user, ['role']) ?? 'Staff';
    final role = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final option in ['Owner', 'Manager', 'Staff'])
              ListTile(
                title: Text(option),
                trailing: option == currentRole
                    ? const Icon(Icons.check, color: indigo)
                    : null,
                onTap: () => Navigator.pop(context, option),
              ),
          ],
        ),
      ),
    );
    if (role == null || role == currentRole || !mounted) return;
    if (!await _confirmAccessChange(
      'Change account role?',
      'This changes ${_text(user, ['email']) ?? 'this user'} from '
          '$currentRole to $role.',
      'Change role',
    )) {
      return;
    }
    await _runUserAction(id, () async {
      await hospitalityApi.postJson(
        'auth/users/$id/role',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'newRole': role},
      );
      return 'Account role updated to $role.';
    });
  }

  Future<void> _linkStaff(Map<String, dynamic> user) async {
    if (!_isOwner || _busyId != null) return;
    final userId = _text(user, ['id']);
    if (userId == null) return;
    final staff = _staff
        .where(
          (member) =>
              (_text(member, ['employmentStatus']) == 'Active' ||
                  _text(member, ['id']) == _text(user, ['staffMemberId'])) &&
              _text(member, ['id']) != null,
        )
        .toList();
    final current = _text(user, ['staffMemberId']);
    final currentIsAvailable = staff.any(
      (member) => _text(member, ['id']) == current,
    );
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Link staff profile'),
        content: DropdownButtonFormField<String>(
          initialValue: currentIsAvailable ? current : '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Staff profile'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Not linked')),
            for (final member in staff)
              if (_text(member, ['id']) case final id?)
                DropdownMenuItem(
                  value: id,
                  enabled: _text(member, ['employmentStatus']) == 'Active',
                  child: Text(
                    '${_staffName(member)}'
                    '${_text(member, ['employmentStatus']) == 'Active' ? '' : ' · inactive'}',
                  ),
                ),
          ],
          onChanged: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    if (!await _confirmAccessChange(
      'Save staff profile link?',
      selected.isEmpty
          ? 'Unlink the staff profile from ${_text(user, ['email']) ?? 'this user'}?'
          : 'Link ${_staffName(staff.firstWhere((member) => _text(member, ['id']) == selected))} to ${_text(user, ['email']) ?? 'this user'}?',
      'Save link',
    )) {
      return;
    }
    await _runUserAction(userId, () async {
      await hospitalityApi.putJson(
        'auth/users/$userId/staff-member',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'staffMemberId': selected.isEmpty ? null : selected},
      );
      return selected.isEmpty
          ? 'Staff profile unlinked.'
          : 'Staff profile linked. The user should sign out and back in for the link to apply to their current session.';
    });
  }

  Future<void> _inviteUser() async {
    if (_busyId != null || _inviting) return;
    final email = TextEditingController();
    var staffMemberId = '';
    final selectedJobRoles = <String>{};
    final invitation = await showDialog<(String, String, Set<String>)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Invite account'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
                onChanged: (_) => setDialogState(() {}),
              ),
              const SizedBox(height: MobileSpacing.sm),
              if (_isOwner) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Operational roles',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                for (final role in _jobRoles)
                  if (role['isAssignable'] == true)
                    if (_text(role, ['roleKey']) case final key?)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(_text(role, ['name']) ?? key),
                        value: selectedJobRoles.contains(key),
                        onChanged: (value) => setDialogState(() {
                          if (value == true) {
                            selectedJobRoles.add(key);
                          } else {
                            selectedJobRoles.remove(key);
                          }
                        }),
                      ),
                if (selectedJobRoles.isEmpty)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Select at least one role.',
                      style: TextStyle(color: MobilePalette.errorText),
                    ),
                  ),
              ],
              const SizedBox(height: MobileSpacing.xs),
              DropdownButtonFormField<String>(
                initialValue: staffMemberId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Staff profile (optional)',
                ),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Not linked')),
                  for (final member in _staff)
                    if (_text(member, ['employmentStatus']) == 'Active')
                      if (_text(member, ['id']) case final id?)
                        DropdownMenuItem(
                          value: id,
                          child: Text(_staffName(member)),
                        ),
                ],
                onChanged: (value) =>
                    setDialogState(() => staffMemberId = value ?? ''),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed:
                  email.text.trim().isEmpty ||
                      _isOwner && selectedJobRoles.isEmpty
                  ? null
                  : () => Navigator.pop(context, (
                      email.text.trim(),
                      staffMemberId,
                      Set<String>.from(selectedJobRoles),
                    )),
              child: const Text('Send invitation'),
            ),
          ],
        ),
      ),
    );
    email.dispose();
    if (invitation == null || !mounted) return;
    final address = invitation.$1;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address)) {
      _showMessage('Enter a valid email address.');
      return;
    }
    setState(() => _inviting = true);
    try {
      final response = await hospitalityApi.postJson(
        'auth/users',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'email': address,
          if (invitation.$2.isNotEmpty) 'staffMemberId': invitation.$2,
        },
      );
      if (_isOwner && invitation.$3.isNotEmpty) {
        try {
          final invitedId = _text(response, ['id']);
          if (invitedId == null) {
            throw const ApiFailure(
              'The invitation response did not include an account ID.',
            );
          }
          await hospitalityApi.putJson(
            'auth/users/$invitedId/job-roles',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
            body: {'jobRoles': invitation.$3.toList()},
          );
        } catch (error) {
          if (!mounted) return;
          _showMessage(
            'Invitation was sent, but role assignment failed: $error',
          );
          await _load();
          return;
        }
      }
      if (!mounted) return;
      _showMessage('Invitation sent to $address.');
      await _load();
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _inviting = false);
    }
  }

  Future<void> _editJobRoles(Map<String, dynamic> user) async {
    if (!_isOwner || _busyId != null) return;
    final id = _text(user, ['id']);
    if (id == null) return;
    final current =
        _selectedJobRoles[id] ??
        ((user['jobRoles'] is List)
            ? (user['jobRoles'] as List).whereType<String>().toSet()
            : <String>{});
    final chosen = Set<String>.from(current);
    final updated = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              MobileSpacing.sectionTop,
              MobileSpacing.xs,
              MobileSpacing.sectionTop,
              MediaQuery.viewInsetsOf(context).bottom + 18,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Application roles',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: enamel,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: MobileSpacing.xxs),
                Text(
                  _text(user, ['email']) ?? '',
                  style: const TextStyle(color: MobilePalette.mutedText),
                ),
                const SizedBox(height: MobileSpacing.sm),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final role in _jobRoles)
                        if (_text(role, ['roleKey']) case final key?)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: chosen.contains(key),
                            title: Text(_text(role, ['name']) ?? key),
                            subtitle: role['isAssignable'] == true
                                ? null
                                : const Text('Permission profile only'),
                            onChanged: role['isAssignable'] == true
                                ? (value) => setDialogState(() {
                                    if (value == true) {
                                      chosen.add(key);
                                    } else {
                                      chosen.remove(key);
                                    }
                                  })
                                : null,
                          ),
                      for (final key in current)
                        if (!_jobRoles.any(
                          (role) => _text(role, ['roleKey']) == key,
                        ))
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: chosen.contains(key),
                            title: Text(key),
                            onChanged: (value) => setDialogState(() {
                              if (value == true) {
                                chosen.add(key);
                              } else {
                                chosen.remove(key);
                              }
                            }),
                          ),
                    ],
                  ),
                ),
                if (user['role'] == 'Staff' && chosen.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: MobileSpacing.xxsPlus),
                    child: Text(
                      'Staff accounts need at least one assigned role.',
                      style: TextStyle(color: MobilePalette.errorText),
                    ),
                  ),
                const SizedBox(height: MobileSpacing.buttonVertical),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Dismiss'),
                    ),
                    const SizedBox(width: MobileSpacing.xs),
                    FilledButton(
                      onPressed: user['role'] == 'Staff' && chosen.isEmpty
                          ? null
                          : () => Navigator.pop(context, chosen),
                      child: const Text('Review roles'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (updated == null ||
        !mounted ||
        updated.length == current.length && updated.containsAll(current)) {
      return;
    }
    if (!await _confirmAccessChange(
      'Save application roles?',
      'These roles change application access for ${_text(user, ['email']) ?? 'this user'}. '
          'They take effect immediately; the user may need to sign in again to refresh navigation.',
      'Save roles',
    )) {
      return;
    }
    await _runUserAction(id, () async {
      final response = await hospitalityApi.putJson(
        'auth/users/$id/job-roles',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'jobRoles': updated.toList()},
      );
      if (response is! Map || response['jobRoles'] is! List) {
        throw const ApiFailure('The job-role update returned invalid data.');
      }
      setState(
        () => _selectedJobRoles[id] = (response['jobRoles'] as List)
            .whereType<String>()
            .toSet(),
      );
      return 'Application roles saved.';
    });
  }

  Future<bool> _confirmAccessChange(
    String title,
    String detail,
    String action,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _runUserAction(
    String id,
    Future<String> Function() action,
  ) async {
    setState(() => _busyId = id);
    try {
      final message = await action();
      if (mounted) _showMessage(message);
      await _load();
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  String _staffName(Map<String, dynamic> member) =>
      '${_text(member, ['firstName']) ?? ''} '
              '${_text(member, ['lastName']) ?? ''}'
          .trim();

  String _jobRoleName(String key) {
    for (final role in _jobRoles) {
      if (_text(role, ['roleKey']) == key) {
        return _text(role, ['name']) ?? key;
      }
    }
    return key;
  }

  static String _permissionKey(
    String controller,
    String action,
    String method,
  ) => '$controller\u001f$action\u001f${method.toUpperCase()}';

  Future<void> _loadRolePermissions(String roleKey) async {
    if (!_canReadRolePermissions || roleKey.isEmpty) {
      setState(() {
        _permissionRows = [];
        _originalPermissionRows = [];
        _permissionMessage = _canReadRolePermissions
            ? null
            : 'Your account does not have permission to view role permissions.';
      });
      return;
    }
    setState(() {
      _permissionLoading = true;
      _permissionMessage = null;
    });
    try {
      final rows = await hospitalityApi.getRows(
        'user-access/role-permissions/${Uri.encodeComponent(roleKey)}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (!mounted) return;
      setState(() {
        _permissionRows = rows;
        _originalPermissionRows = rows
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
      });
    } catch (error) {
      if (mounted) setState(() => _permissionMessage = error.toString());
    } finally {
      if (mounted) setState(() => _permissionLoading = false);
    }
  }

  bool get _hasPermissionChanges {
    final originals = {
      for (final row in _originalPermissionRows)
        _permissionKey(
          _text(row, ['controller']) ?? '',
          _text(row, ['action']) ?? '',
          _text(row, ['httpMethod']) ?? '',
        ): row['overrideAllowed'],
    };
    return _permissionRows.any((row) {
      final key = _permissionKey(
        _text(row, ['controller']) ?? '',
        _text(row, ['action']) ?? '',
        _text(row, ['httpMethod']) ?? '',
      );
      return originals[key] != row['overrideAllowed'];
    });
  }

  void _updatePermission(String key, String value) {
    setState(() {
      _permissionRows = _permissionRows.map((row) {
        final rowKey = _permissionKey(
          _text(row, ['controller']) ?? '',
          _text(row, ['action']) ?? '',
          _text(row, ['httpMethod']) ?? '',
        );
        if (rowKey != key) return row;
        return {
          ...row,
          'overrideAllowed': value == 'default' ? null : value == 'allow',
        };
      }).toList();
    });
  }

  Future<void> _saveRolePermissions() async {
    if (!_canUpdatePermissions || !_hasPermissionChanges) return;
    if (!await _confirmAccessChange(
      'Save role permissions?',
      'These permission changes take effect immediately for users assigned this role.',
      'Save permissions',
    )) {
      return;
    }
    final originals = {
      for (final row in _originalPermissionRows)
        _permissionKey(
          _text(row, ['controller']) ?? '',
          _text(row, ['action']) ?? '',
          _text(row, ['httpMethod']) ?? '',
        ): row['overrideAllowed'],
    };
    final changes = _permissionRows
        .where((row) {
          final key = _permissionKey(
            _text(row, ['controller']) ?? '',
            _text(row, ['action']) ?? '',
            _text(row, ['httpMethod']) ?? '',
          );
          return originals[key] != row['overrideAllowed'];
        })
        .map(
          (row) => {
            'controller': row['controller'],
            'action': row['action'],
            'httpMethod': row['httpMethod'],
            'allowed': row['overrideAllowed'],
          },
        )
        .toList();
    setState(() => _permissionSaving = true);
    try {
      await hospitalityApi.putJsonList(
        'user-access/role-permissions/${Uri.encodeComponent(_permissionRole)}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: changes,
      );
      if (!mounted) return;
      setState(() {
        _originalPermissionRows = _permissionRows
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
        _permissionMessage = 'Role permissions saved and enforced immediately.';
      });
    } catch (error) {
      if (mounted) setState(() => _permissionMessage = error.toString());
    } finally {
      if (mounted) setState(() => _permissionSaving = false);
    }
  }

  Future<void> _createJobRole() async {
    final name = _newRoleName.text.trim();
    if (!_canCreateRole || name.isEmpty) return;
    if (!await _confirmAccessChange(
      'Create tenant role?',
      'Create “$name” with no permissions by default.',
      'Create role',
    )) {
      return;
    }
    setState(() => _roleSaving = true);
    try {
      final response = await hospitalityApi.postJson(
        'user-access/role-permissions/roles',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'name': name},
      );
      if (response is! Map) {
        throw const ApiFailure('The role creation returned invalid data.');
      }
      final created = Map<String, dynamic>.from(response);
      if (!mounted) return;
      setState(() {
        _jobRoles = [..._jobRoles, created]
          ..sort(
            (left, right) => (_text(left, ['name']) ?? '').compareTo(
              _text(right, ['name']) ?? '',
            ),
          );
        _permissionRole = _text(created, ['roleKey']) ?? '';
        _roleNameEdit.text = _text(created, ['name']) ?? '';
        _newRoleName.clear();
        _permissionMessage = 'Role created. Configure its permissions below.';
      });
      await _loadRolePermissions(_permissionRole);
    } catch (error) {
      if (mounted) setState(() => _permissionMessage = error.toString());
    } finally {
      if (mounted) setState(() => _roleSaving = false);
    }
  }

  Future<void> _renameJobRole() async {
    final role = _jobRoles.where(
      (item) => _text(item, ['roleKey']) == _permissionRole,
    );
    if (!_canRenameRole || role.isEmpty || role.first['isCustom'] != true) {
      return;
    }
    final name = _roleNameEdit.text.trim();
    if (name.isEmpty) return;
    if (!await _confirmAccessChange(
      'Rename tenant role?',
      'Rename “${_text(role.first, ['name'])}” to “$name”?',
      'Rename role',
    )) {
      return;
    }
    setState(() => _roleSaving = true);
    try {
      await hospitalityApi.putJson(
        'user-access/role-permissions/roles/${Uri.encodeComponent(_permissionRole)}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'name': name},
      );
      if (!mounted) return;
      setState(() {
        _jobRoles = _jobRoles.map((item) {
          if (_text(item, ['roleKey']) != _permissionRole) return item;
          return {...item, 'name': name};
        }).toList();
        _permissionMessage = 'Role name updated.';
      });
    } catch (error) {
      if (mounted) setState(() => _permissionMessage = error.toString());
    } finally {
      if (mounted) setState(() => _roleSaving = false);
    }
  }

  Future<void> _deleteJobRole() async {
    final role = _jobRoles.where(
      (item) => _text(item, ['roleKey']) == _permissionRole,
    );
    if (!_canDeleteRole || role.isEmpty || role.first['isCustom'] != true) {
      return;
    }
    if (!await _confirmAccessChange(
      'Delete tenant role?',
      'Delete “${_text(role.first, ['name'])}”? It cannot be assigned to any user.',
      'Delete role',
    )) {
      return;
    }
    setState(() => _roleSaving = true);
    try {
      await hospitalityApi.deleteJson(
        'user-access/role-permissions/roles/${Uri.encodeComponent(_permissionRole)}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (!mounted) return;
      final remaining = _jobRoles
          .where((item) => _text(item, ['roleKey']) != _permissionRole)
          .toList();
      final nextRole = remaining.isEmpty
          ? ''
          : (_text(remaining.first, ['roleKey']) ?? '');
      setState(() {
        _jobRoles = remaining;
        _permissionRole = nextRole;
        _permissionMessage = 'Role deleted.';
      });
      await _loadRolePermissions(nextRole);
    } catch (error) {
      if (mounted) setState(() => _permissionMessage = error.toString());
    } finally {
      if (mounted) setState(() => _roleSaving = false);
    }
  }

  @override
  void dispose() {
    _newRoleName.dispose();
    _roleNameEdit.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('User access'),
      actions: [
        IconButton(
          tooltip: 'Refresh user access',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _AdminError(message: _error!, onRetry: _load)
        : !_canViewUsers && !_canManageRoles && !_canInviteUsers
        ? const _AdminEmpty(
            message:
                'Your account is not permitted to manage tenant users or roles.',
          )
        : Column(
            children: [
              if (_canViewUsers && _canManageRoles)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MobileSpacing.fieldInset,
                    MobileSpacing.xs,
                    MobileSpacing.fieldInset,
                    MobileSpacing.xxs,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'users',
                          label: Text('Users'),
                          icon: Icon(Icons.people_outline),
                        ),
                        ButtonSegment(
                          value: 'permissions',
                          label: Text('Roles & permissions'),
                          icon: Icon(Icons.security_outlined),
                        ),
                      ],
                      selected: {_activeTab},
                      onSelectionChanged: (selection) {
                        final tab = selection.first;
                        setState(() {
                          _activeTab = tab;
                          if (tab == 'permissions') {
                            _roleNameEdit.text = _jobRoleName(_permissionRole);
                          }
                        });
                        if (tab == 'permissions') {
                          _loadRolePermissions(_permissionRole);
                        }
                      },
                    ),
                  ),
                ),
              Expanded(
                child: _activeTab == 'permissions' && _canManageRoles
                    ? _buildRolePermissions()
                    : _canViewUsers
                    ? _buildAccounts()
                    : const _AdminEmpty(
                        message:
                            'Your account can invite users but cannot view the account list.',
                      ),
              ),
            ],
          ),
    floatingActionButton: _canInviteUsers
        ? FloatingActionButton.extended(
            onPressed:
                _loading ||
                    _inviting ||
                    _busyId != null ||
                    _isOwner &&
                        !_jobRoles.any((role) => role['isAssignable'] == true)
                ? null
                : _inviteUser,
            icon: _inviting
                ? const SizedBox(
                    width: MobileLayout.inlineProgressIndicatorSize,
                    height: MobileLayout.inlineProgressIndicatorSize,
                    child: CircularProgressIndicator(
                      strokeWidth: MobileLayout.progressStrokeWidth,
                    ),
                  )
                : const Icon(Icons.person_add_alt),
            label: Text(_inviting ? 'Sending invitation…' : 'Invite account'),
          )
        : null,
  );

  Widget _buildAccounts() => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      children: [
        Text(
          'Tenant accounts',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: enamel,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: MobileSpacing.dense),
        const Text(
          'Search accounts, assign application roles, and link staff profiles.',
          style: TextStyle(color: MobilePalette.mutedText),
        ),
        const SizedBox(height: MobileSpacing.fieldInset),
        TextField(
          onChanged: (value) => setState(() {
            _search = value;
            _accountPage = 1;
          }),
          decoration: const InputDecoration(
            hintText: 'Search email or role',
            prefixIcon: Icon(Icons.search),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: MobileSpacing.fieldInset),
        if (_users.isEmpty)
          const _AdminEmpty(message: 'No tenant accounts are available.')
        else if (_visibleUsers.isEmpty)
          _AdminEmpty(message: 'No accounts match “$_search”.')
        else
          for (final user in _pagedUsers) ...[
            _userCard(user),
            const SizedBox(height: MobileSpacing.xs),
          ],
        if (_visibleUsers.length > _accountPageSize)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Page $_accountPage of ${(_visibleUsers.length / _accountPageSize).ceil()}',
                style: const TextStyle(color: MobilePalette.mutedText),
              ),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Previous page',
                    onPressed: _accountPage > 1
                        ? () => setState(() => _accountPage--)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    tooltip: 'Next page',
                    onPressed:
                        _accountPage * _accountPageSize < _visibleUsers.length
                        ? () => setState(() => _accountPage++)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ],
          ),
      ],
    ),
  );

  Widget _buildRolePermissions() {
    final selectedRole = _jobRoles.where(
      (role) => _text(role, ['roleKey']) == _permissionRole,
    );
    final role = selectedRole.isEmpty ? null : selectedRole.first;
    final isCustom = role?['isCustom'] == true;
    final canEditSelectedRole = _canUpdatePermissions && (_isOwner || isCustom);
    final filtered = _permissionRows.where((permission) {
      final query = _permissionSearch.trim().toLowerCase();
      if (query.isEmpty) return true;
      return [
        _text(permission, ['controller']),
        _text(permission, ['action']),
        _text(permission, ['httpMethod']),
      ].whereType<String>().any((value) => value.toLowerCase().contains(query));
    }).toList();
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final permission in filtered) {
      final controller = _text(permission, ['controller']) ?? 'Other';
      groups.putIfAbsent(controller, () => []).add(permission);
    }

    return ListView(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      children: [
        Text(
          'Roles & permissions',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: enamel,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: MobileSpacing.dense),
        const Text(
          'Configure which API actions each operational role can use.',
          style: TextStyle(color: MobilePalette.mutedText),
        ),
        if (_canCreateRole) ...[
          const SizedBox(height: MobileSpacing.md),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _newRoleName,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: 'Create tenant role',
                    hintText: 'e.g. Night auditor',
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: MobileSpacing.xs),
              FilledButton.tonal(
                onPressed: _roleSaving ? null : _createJobRole,
                child: const Text('Add'),
              ),
            ],
          ),
        ],
        if (_jobRoles.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: MobileSpacing.sectionTop),
            child: _AdminEmpty(message: 'No tenant roles are available.'),
          )
        else ...[
          const SizedBox(height: MobileSpacing.buttonVertical),
          DropdownButtonFormField<String>(
            initialValue: _permissionRole.isEmpty ? null : _permissionRole,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Operational role'),
            items: [
              for (final item in _jobRoles)
                if (_text(item, ['roleKey']) case final key?)
                  DropdownMenuItem(
                    value: key,
                    child: Text(
                      '${_text(item, ['name']) ?? key}'
                      '${item['isAssignable'] == true ? '' : ' · permission profile only'}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
            ],
            onChanged: _roleSaving || _permissionLoading
                ? null
                : (value) {
                    if (value == null) return;
                    setState(() {
                      _permissionRole = value;
                      _roleNameEdit.text = _jobRoleName(value);
                    });
                    _loadRolePermissions(value);
                  },
          ),
          if (isCustom && (_canRenameRole || _canDeleteRole)) ...[
            const SizedBox(height: MobileSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _roleNameEdit,
                    maxLength: 80,
                    decoration: const InputDecoration(
                      labelText: 'Selected role name',
                      counterText: '',
                    ),
                  ),
                ),
                if (_canRenameRole) ...[
                  const SizedBox(width: MobileSpacing.xs),
                  OutlinedButton(
                    onPressed: _roleSaving ? null : _renameJobRole,
                    child: const Text('Rename'),
                  ),
                ],
                if (_canDeleteRole) ...[
                  const SizedBox(width: MobileSpacing.xxs),
                  IconButton(
                    tooltip: 'Delete role',
                    onPressed: _roleSaving ? null : _deleteJobRole,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ],
            ),
          ],
          if (!_canReadRolePermissions)
            const Padding(
              padding: EdgeInsets.only(top: MobileSpacing.sm),
              child: Text(
                'Your account does not have permission to view role permissions.',
                style: TextStyle(color: MobilePalette.mutedText),
              ),
            )
          else ...[
            const SizedBox(height: MobileSpacing.sm),
            TextField(
              onChanged: (value) => setState(() => _permissionSearch = value),
              decoration: const InputDecoration(
                labelText: 'Filter actions',
                hintText: 'Controller, action, or method',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: MobileSpacing.xs),
            const Text(
              'Default follows the built-in role baseline. Allow or Deny overrides it; Reset returns to the baseline. Owner access cannot be removed.',
              style: TextStyle(color: MobilePalette.mutedText),
            ),
            const SizedBox(height: MobileSpacing.xs),
            if (!_isOwner && !isCustom)
              const Text(
                'Managers can edit custom roles only. Server-side restrictions still apply.',
                style: TextStyle(color: MobilePalette.mutedText),
              ),
            if (_permissionMessage != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xs),
                child: Text(
                  _permissionMessage!,
                  style: TextStyle(
                    color:
                        _permissionMessage!.contains('saved') ||
                            _permissionMessage!.contains('created') ||
                            _permissionMessage!.contains('deleted')
                        ? MobilePalette.strongSuccessText
                        : MobilePalette.errorText,
                  ),
                ),
              ),
            if (_permissionLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(MobileSpacing.xl),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (filtered.isEmpty)
              const _AdminEmpty(message: 'No actions match the filter.')
            else
              for (final entry in groups.entries)
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    title: Text(entry.key),
                    subtitle: Text('${entry.value.length} actions'),
                    children: [
                      for (final permission in entry.value)
                        _permissionTile(permission, canEditSelectedRole),
                    ],
                  ),
                ),
            if (_canUpdatePermissions) ...[
              const SizedBox(height: MobileSpacing.xs),
              FilledButton.icon(
                onPressed:
                    !canEditSelectedRole ||
                        _permissionSaving ||
                        _permissionLoading ||
                        !_hasPermissionChanges
                    ? null
                    : _saveRolePermissions,
                icon: _permissionSaving
                    ? const SizedBox(
                        width: MobileSpacing.sectionTop,
                        height: MobileSpacing.sectionTop,
                        child: CircularProgressIndicator(
                          strokeWidth: MobileLayout.progressStrokeWidth,
                        ),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_permissionSaving ? 'Saving…' : 'Save permissions'),
              ),
            ],
          ],
        ],
      ],
    );
  }

  Widget _permissionTile(Map<String, dynamic> permission, bool canEdit) {
    final controller = _text(permission, ['controller']) ?? '';
    final action = _text(permission, ['action']) ?? '';
    final method = _text(permission, ['httpMethod']) ?? '';
    final allowedByDefault = permission['defaultAllowed'] == true;
    final override = permission['overrideAllowed'];
    final effective = override is bool ? override : allowedByDefault;
    final key = _permissionKey(controller, action, method);
    final subtitle =
        '$method · ${effective ? 'Allowed' : 'Denied'}'
        '${override == null ? ' by default' : ' by override'}';
    return LayoutBuilder(
      builder: (context, constraints) {
        final dropdown = DropdownButtonFormField<String>(
          initialValue: override == null
              ? 'default'
              : override == true
              ? 'allow'
              : 'deny',
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Configuration',
            contentPadding: EdgeInsets.symmetric(
              horizontal: MobileSpacing.xs,
              vertical: MobileSpacing.xxsPlus,
            ),
          ),
          items: [
            DropdownMenuItem(
              value: 'default',
              child: Text('Default (${allowedByDefault ? 'allow' : 'deny'})'),
            ),
            const DropdownMenuItem(value: 'allow', child: Text('Allow')),
            const DropdownMenuItem(value: 'deny', child: Text('Deny')),
          ],
          onChanged: canEdit
              ? (value) {
                  if (value != null) _updatePermission(key, value);
                }
              : null,
        );
        if (constraints.maxWidth < MobileLayout.compactControlBreakpoint) {
          return Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MobileSpacing.md,
              vertical: MobileSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(action, style: Theme.of(context).textTheme.titleMedium),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: MobileSpacing.xs),
                dropdown,
              ],
            ),
          );
        }
        return ListTile(
          title: Text(action),
          subtitle: Text(subtitle),
          trailing: SizedBox(
            width: MobileLayout.permissionDropdownWidth,
            child: dropdown,
          ),
        );
      },
    );
  }

  Widget _userCard(Map<String, dynamic> user) {
    final id = _text(user, ['id']);
    final email = _text(user, ['email']) ?? 'Account';
    final roles =
        _selectedJobRoles[id] ??
        ((user['jobRoles'] is List)
            ? (user['jobRoles'] as List).whereType<String>().toSet()
            : <String>{});
    final linkedStaff = _text(user, ['staffMemberId']);
    return Card(
      child: ExpansionTile(
        leading: CircleAvatar(
          backgroundColor: MobilePalette.infoSurface,
          child: Text(
            email.characters.first.toUpperCase(),
            style: const TextStyle(color: indigo, fontWeight: FontWeight.w700),
          ),
        ),
        title: Text(
          email,
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${_text(user, ['role']) ?? 'Staff'} · '
          '${user['isActive'] == true ? 'Active' : 'Inactive'}'
          '${linkedStaff == null ? '' : ' · Staff linked'}',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          _AdminKeyValue(
            label: 'Staff profile',
            value: linkedStaff ?? 'Not linked',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Application roles',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: MobilePalette.mutedText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xxsPlus),
          if (roles.isEmpty)
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'No roles assigned',
                style: TextStyle(color: MobilePalette.mutedText),
              ),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: MobileSpacing.xxsPlus,
                runSpacing: MobileSpacing.xxsPlus,
                children: [
                  for (final role in roles)
                    Chip(label: Text(_jobRoleName(role))),
                ],
              ),
            ),
          if (_isOwner) ...[
            const SizedBox(height: MobileSpacing.xs),
            Wrap(
              spacing: MobileSpacing.xs,
              runSpacing: MobileSpacing.xs,
              children: [
                OutlinedButton(
                  onPressed: id == null || _busyId != null
                      ? null
                      : () => _editJobRoles(user),
                  child: const Text('Edit application roles'),
                ),
                OutlinedButton(
                  onPressed: id == null || _busyId != null
                      ? null
                      : () => _linkStaff(user),
                  child: const Text('Link staff profile'),
                ),
                FilledButton.tonal(
                  onPressed: id == null || _busyId != null
                      ? null
                      : () => _changeRole(user),
                  child: const Text('Change account role'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

String _taxPercentage(dynamic value) {
  final decimal = value is num ? value.toDouble() : double.tryParse('$value');
  if (decimal == null) return '—';
  return (decimal * 100).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

class TaxRatesScreen extends StatefulWidget {
  const TaxRatesScreen({
    super.key,
    required this.session,
    required this.venueId,
  });

  final MobileSession session;
  final String? venueId;

  @override
  State<TaxRatesScreen> createState() => _TaxRatesScreenState();
}

class _TaxRatesScreenState extends State<TaxRatesScreen> {
  List<Map<String, dynamic>> _rates = [];
  bool _loading = true;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await hospitalityApi.getRows(
        'tax-rates',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: widget.venueId == null ? const {} : {'venueId': widget.venueId!},
      );
      if (!mounted) return;
      setState(() {
        _rates = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _editRate(Map<String, dynamic>? rate) async {
    if (widget.venueId == null) {
      _message('Select a venue before configuring tax rates.');
      return;
    }
    final category = TextEditingController(
      text: _text(rate, ['category']) ?? '',
    );
    final existingDecimal = rate?['ratePercentage'] is num
        ? (rate!['ratePercentage'] as num).toDouble()
        : double.tryParse('${rate?['ratePercentage']}');
    final percentage = TextEditingController(
      text: existingDecimal == null
          ? ''
          : (existingDecimal * 100)
                .toStringAsFixed(2)
                .replaceFirst(RegExp(r'\.?0+$'), ''),
    );
    final result = await showDialog<(String, double)>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(rate == null ? 'Add tax rate' : 'Edit tax rate'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: category,
              decoration: const InputDecoration(
                labelText: 'Category',
                helperText: 'Leave blank for the default rate.',
              ),
            ),
            const SizedBox(height: MobileSpacing.buttonVertical),
            TextField(
              controller: percentage,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Rate percentage',
                suffixText: '%',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final percent = double.tryParse(percentage.text.trim());
              if (percent == null || percent < 0 || percent > 100) return;
              Navigator.pop(context, (category.text.trim(), percent / 100));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    category.dispose();
    percentage.dispose();
    if (result == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final id = _text(rate, ['id']);
      if (id == null) {
        await hospitalityApi.postJson(
          'tax-rates',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': widget.venueId!},
          body: {
            'category': result.$1.isEmpty ? null : result.$1,
            'ratePercentage': result.$2,
          },
        );
      } else {
        await hospitalityApi.putJson(
          'tax-rates/$id',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {'ratePercentage': result.$2},
        );
      }
      if (mounted) _message('Tax rate saved.');
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deactivate(Map<String, dynamic> rate) async {
    final id = _text(rate, ['id']);
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deactivate tax rate?'),
        content: const Text('This rate will no longer be applied.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await hospitalityApi.deleteJson(
        'tax-rates/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Tax rates'),
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _AdminError(message: _error!, onRetry: _load)
        : widget.venueId == null
        ? const _AdminEmpty(
            message: 'Select a venue to view and manage its tax rates.',
          )
        : _rates.isEmpty
        ? const _AdminEmpty(message: 'No tax rates are configured here yet.')
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              children: [
                for (final rate in _rates)
                  Card(
                    child: ListTile(
                      title: Text(
                        _text(rate, ['category']) ?? 'Default rate',
                        style: const TextStyle(
                          color: enamel,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        '${_taxPercentage(rate['ratePercentage'])}% · '
                        '${rate['isActive'] == true ? 'Active' : 'Inactive'}',
                      ),
                      trailing: PopupMenuButton<String>(
                        enabled: !_saving,
                        onSelected: (action) {
                          if (action == 'edit') _editRate(rate);
                          if (action == 'deactivate') _deactivate(rate);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(
                            value: 'deactivate',
                            child: Text('Deactivate'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
    floatingActionButton: widget.venueId == null
        ? null
        : FloatingActionButton.extended(
            onPressed: _saving ? null : () => _editRate(null),
            icon: const Icon(Icons.add),
            label: const Text('Add tax rate'),
          ),
  );
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.onOpenTaxRates,
    required this.onOpenIntegrations,
    required this.onOpenSubscription,
  });

  final VoidCallback onOpenTaxRates;
  final VoidCallback onOpenIntegrations;
  final VoidCallback onOpenSubscription;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _savingTheme = false;
  String? _error;

  Future<void> _selectTheme(ThemeMode mode) async {
    setState(() {
      _savingTheme = true;
      _error = null;
    });
    try {
      await setMobileThemeMode(mode);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _savingTheme = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: ListView(
      padding: const EdgeInsets.all(MobileSpacing.md),
      children: [
        Text('Appearance', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: MobileSpacing.xs),
        const Text('Choose Light, Dark, or follow your device setting.'),
        const SizedBox(height: MobileSpacing.sm),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(MobileSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: mobileThemeMode,
                  builder: (context, mode, _) => SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text('Light'),
                        icon: Icon(Icons.light_mode_outlined),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text('Dark'),
                        icon: Icon(Icons.dark_mode_outlined),
                      ),
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('System'),
                        icon: Icon(Icons.settings_brightness_outlined),
                      ),
                    ],
                    selected: {mode},
                    onSelectionChanged: _savingTheme
                        ? null
                        : (selection) => _selectTheme(selection.first),
                  ),
                ),
                if (_savingTheme) ...[
                  const SizedBox(height: MobileSpacing.buttonVertical),
                  const LinearProgressIndicator(),
                ],
                ValueListenableBuilder<String?>(
                  valueListenable: mobileThemePreferenceError,
                  builder: (context, preferenceError, _) {
                    final message = _error ?? preferenceError;
                    if (message == null) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(
                        top: MobileSpacing.buttonVertical,
                      ),
                      child: Text(
                        message,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: MobileSpacing.lg),
        Text(
          'Business settings',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: enamel,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: MobileSpacing.xs),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.percent_outlined),
                title: const Text('Tax rates'),
                subtitle: const Text(
                  'Configure venue and category-specific rates',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: widget.onOpenTaxRates,
              ),
              const Divider(height: MobileLayout.dividerExtent),
              ListTile(
                leading: const Icon(Icons.integration_instructions_outlined),
                title: const Text('Integrations & operations'),
                subtitle: const Text(
                  'API keys, webhooks, and notification templates',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: widget.onOpenIntegrations,
              ),
              const Divider(height: MobileLayout.dividerExtent),
              ListTile(
                leading: const Icon(Icons.receipt_long_outlined),
                title: const Text('Subscription & billing'),
                subtitle: const Text(
                  'Plans, subscription payments, and invoices',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: widget.onOpenSubscription,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  Map<String, dynamic>? _profile;
  String? _error;
  bool _loading = true;
  bool _uploadingPhoto = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await hospitalityApi.getJson(
        'auth/me',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (response is! Map) {
        throw const ApiFailure('The profile response is invalid.');
      }
      if (!mounted) return;
      setState(() {
        _profile = Map<String, dynamic>.from(response);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _uploadPhoto() async {
    try {
      final image = await MobileImageUpload.pickFromGallery();
      if (image == null || !mounted) return;
      setState(() {
        _uploadingPhoto = true;
        _error = null;
      });
      final result = await image.upload(
        hospitalityApi,
        tenant: widget.session.tenant,
        path: 'auth/me/photo',
      );
      if (result is! Map ||
          result['profilePhotoUrl'] is! String ||
          (result['profilePhotoUrl'] as String).trim().isEmpty) {
        throw const ApiFailure('The profile photo response is invalid.');
      }
      if (!mounted) return;
      setState(() {
        _profile = {...?_profile, 'profilePhotoUrl': result['profilePhotoUrl']};
      });
      _message('Profile photo updated.');
    } catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  Widget _profileAvatar() {
    final photoUrl = _text(_profile, ['profilePhotoUrl']);
    return NetworkPhoto(
      url: photoUrl,
      size: MobileLayout.accountAvatarSize,
      borderRadius: MobileLayout.accountAvatarSize / 2,
      placeholderIcon: Icons.account_circle_outlined,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('My profile'),
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _AdminError(message: _error!, onRetry: _load)
        : ListView(
            padding: const EdgeInsets.all(MobileSpacing.sectionTop),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(MobileSpacing.sectionTop),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipOval(
                        child: SizedBox(
                          width: MobileLayout.accountAvatarSize,
                          height: MobileLayout.accountAvatarSize,
                          child: _profileAvatar(),
                        ),
                      ),
                      const SizedBox(height: MobileSpacing.sm),
                      Text(
                        _text(_profile, ['email']) ?? widget.session.email,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: enamel,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${_text(_profile, ['role']) ?? 'Tenant user'} · ${widget.session.tenant}',
                        style: const TextStyle(color: MobilePalette.mutedText),
                      ),
                      const Divider(height: MobileSpacing.xl),
                      for (final entry in _profile!.entries)
                        if (entry.value != null &&
                            entry.value is! Map &&
                            entry.value is! List)
                          _AdminKeyValue(
                            label: entry.key,
                            value: entry.value.toString(),
                          ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: MobileSpacing.fieldInset),
              Text(
                'Profile photo',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: MobileSpacing.xxs),
              const Text(
                'JPEG, PNG, WebP, or GIF. Maximum size: 10 MB.',
                style: TextStyle(color: MobilePalette.mutedText),
              ),
              const SizedBox(height: MobileSpacing.buttonVertical),
              FilledButton.icon(
                onPressed: _uploadingPhoto ? null : _uploadPhoto,
                icon: _uploadingPhoto
                    ? const SizedBox(
                        width: MobileSpacing.sectionTop,
                        height: MobileSpacing.sectionTop,
                        child: CircularProgressIndicator(
                          strokeWidth: MobileLayout.progressStrokeWidth,
                        ),
                      )
                    : const Icon(Icons.camera_alt_outlined),
                label: Text(_uploadingPhoto ? 'Uploading…' : 'Choose photo'),
              ),
            ],
          ),
  );
}

class IntegrationsScreen extends StatefulWidget {
  const IntegrationsScreen({
    super.key,
    required this.session,
    this.initialTab = 'api-keys',
    this.apiKeysOnly = false,
  });

  final MobileSession session;
  final String initialTab;
  final bool apiKeysOnly;

  @override
  State<IntegrationsScreen> createState() => _IntegrationsScreenState();
}

class _IntegrationsScreenState extends State<IntegrationsScreen> {
  List<Map<String, dynamic>> _keys = [];
  List<Map<String, dynamic>> _webhooks = [];
  List<Map<String, dynamic>> _templates = [];
  List<Map<String, dynamic>> _channels = [];
  List<Map<String, dynamic>> _channelReviews = [];
  String _integrationTab = 'api-keys';
  bool _loading = true;
  String? _error;
  String? _apiKeyError;
  String? _webhookError;
  String? _templateError;
  String? _channelError;
  String? _busyId;
  bool _canManageApiKeys = true;
  bool _canManageTemplates = false;

  @override
  void initState() {
    super.initState();
    _integrationTab = widget.initialTab;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _apiKeyError = null;
      _webhookError = null;
      _templateError = null;
      _channelError = null;
    });
    try {
      String? apiKeyError;
      String? webhookError;
      String? templateError;
      String? channelError;
      final results = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'auth/me',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi
            .getRows(
              'api-keys',
              principal: ApiPrincipal.tenant,
              tenant: widget.session.tenant,
            )
            .catchError((Object error) {
              apiKeyError = error.toString();
              return <Map<String, dynamic>>[];
            }),
        hospitalityApi
            .getRows(
              'webhooks',
              principal: ApiPrincipal.tenant,
              tenant: widget.session.tenant,
            )
            .catchError((Object error) {
              webhookError = error.toString();
              return <Map<String, dynamic>>[];
            }),
        hospitalityApi
            .getRows(
              'notification-templates',
              principal: ApiPrincipal.tenant,
              tenant: widget.session.tenant,
            )
            .catchError((Object error) {
              templateError = error.toString();
              return <Map<String, dynamic>>[];
            }),
        hospitalityApi
            .getRows(
              'storefront/channels',
              principal: ApiPrincipal.tenant,
              tenant: widget.session.tenant,
            )
            .catchError((Object error) {
              channelError = error.toString();
              return <Map<String, dynamic>>[];
            }),
        hospitalityApi
            .getRows(
              'storefront/channels/reviews',
              principal: ApiPrincipal.tenant,
              tenant: widget.session.tenant,
            )
            .catchError((Object error) {
              channelError ??= error.toString();
              return <Map<String, dynamic>>[];
            }),
      ]);
      if (!mounted) return;
      final profile = results[0];
      if (profile is! Map) {
        throw const FormatException('The integrations profile is invalid.');
      }
      final role = _text(Map<String, dynamic>.from(profile), ['role']);
      setState(() {
        _canManageApiKeys = role == 'Owner';
        _canManageTemplates = role == 'Owner' || role == 'Manager';
        if (!_canManageApiKeys &&
            _integrationTab == 'api-keys' &&
            !widget.apiKeysOnly) {
          _integrationTab = 'webhooks';
        }
        _keys = results[1] as List<Map<String, dynamic>>;
        _webhooks = results[2] as List<Map<String, dynamic>>;
        _templates = results[3] as List<Map<String, dynamic>>;
        _channels = results[4] as List<Map<String, dynamic>>;
        _channelReviews = results[5] as List<Map<String, dynamic>>;
        _apiKeyError = apiKeyError;
        _webhookError = webhookError;
        _templateError = templateError;
        _channelError = channelError;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _createApiKey() async {
    if (!_canManageApiKeys) {
      _message('Only tenant owners can create API keys.');
      return;
    }
    final name = TextEditingController();
    String? role;
    DateTime? expiresAt;
    final result = await showDialog<(String, String, DateTime?)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create API key'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  maxLength: 100,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(labelText: 'Key name'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'Access role'),
                  items: const [
                    DropdownMenuItem(value: 'Staff', child: Text('Staff')),
                    DropdownMenuItem(value: 'Manager', child: Text('Manager')),
                  ],
                  onChanged: (value) {
                    setDialogState(() => role = value);
                  },
                ),
                const SizedBox(height: MobileSpacing.xs),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    expiresAt == null
                        ? 'No expiration'
                        : 'Expires ${MaterialLocalizations.of(context).formatMediumDate(expiresAt!)}',
                  ),
                  subtitle: const Text('Optional'),
                  trailing: Wrap(
                    children: [
                      IconButton(
                        tooltip: 'Set expiration date',
                        onPressed: () async {
                          final now = DateTime.now();
                          final selected = await showDatePicker(
                            context: context,
                            initialDate:
                                expiresAt ?? now.add(const Duration(days: 30)),
                            firstDate: DateTime(now.year, now.month, now.day),
                            lastDate: MobileDateBounds.latest(),
                          );
                          if (selected != null) {
                            setDialogState(
                              () => expiresAt = DateTime(
                                selected.year,
                                selected.month,
                                selected.day,
                                23,
                                59,
                                59,
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.calendar_today_outlined),
                      ),
                      if (expiresAt != null)
                        IconButton(
                          tooltip: 'Clear expiration',
                          onPressed: () =>
                              setDialogState(() => expiresAt = null),
                          icon: const Icon(Icons.clear),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: name.text.trim().isEmpty || role == null
                  ? null
                  : () => Navigator.pop(context, (
                      name.text.trim(),
                      role!,
                      expiresAt,
                    )),
              child: const Text('Create key'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    if (result == null || !mounted) return;
    setState(() => _busyId = 'api-key-create');
    try {
      final response = await hospitalityApi.postJson(
        'api-keys',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'name': result.$1,
          'role': result.$2,
          'expiresAt': result.$3?.toUtc().toIso8601String(),
        },
      );
      if (response is! Map || response['key'] is! String) {
        throw const FormatException(
          'The API did not return the one-time API key.',
        );
      }
      if (mounted) {
        await _showSecret('API key created', response['key'] as String);
      }
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _createWebhook() async {
    final values = await _askFields('Create webhook', const [
      ('url', 'HTTPS endpoint URL'),
      ('eventTypes', 'Event types'),
    ]);
    if (values == null || !mounted) return;
    final uri = Uri.tryParse(values['url'] ?? '');
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      _message('Enter a valid HTTPS webhook URL.');
      return;
    }
    try {
      final result = await hospitalityApi.postJson(
        'webhooks',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: values,
      );
      if (result is Map && result['secret'] is String && mounted) {
        await _showSecret('Webhook secret', result['secret'] as String);
      }
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<Map<String, String>?> _askFields(
    String title,
    List<(String, String)> fields,
  ) async {
    final controllers = {
      for (final field in fields) field.$1: TextEditingController(),
    };
    try {
      final result = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final field in fields)
                Padding(
                  padding: const EdgeInsets.only(
                    bottom: MobileSpacing.buttonVertical,
                  ),
                  child: TextField(
                    controller: controllers[field.$1],
                    decoration: InputDecoration(labelText: field.$2),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (result != true) return null;
      final values = {
        for (final field in fields)
          field.$1: controllers[field.$1]!.text.trim(),
      };
      if (values.values.any((value) => value.isEmpty)) {
        _message('Fill in every field.');
        return null;
      }
      return values;
    } finally {
      for (final controller in controllers.values) {
        controller.dispose();
      }
    }
  }

  Future<void> _showSecret(String title, String secret) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SelectableText(
        '$secret\n\nCopy and store this value now. It cannot be retrieved again.',
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );

  Future<void> _createTemplateOverride() async {
    if (!_canManageTemplates) {
      _message(
        'Only tenant owners and managers can create template overrides.',
      );
      return;
    }
    final key = TextEditingController();
    final locale = TextEditingController(
      text: Localizations.localeOf(context).toLanguageTag(),
    );
    final category = TextEditingController();
    final subject = TextEditingController();
    final body = TextEditingController();
    String? channel;
    try {
      final result = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('New notification override'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: key,
                    maxLength: 100,
                    decoration: const InputDecoration(
                      labelText: 'Template key',
                    ),
                  ),
                  const SizedBox(height: MobileSpacing.xs),
                  DropdownButtonFormField<String>(
                    initialValue: channel,
                    decoration: const InputDecoration(labelText: 'Channel'),
                    items: const [
                      DropdownMenuItem(value: 'Email', child: Text('Email')),
                      DropdownMenuItem(value: 'Push', child: Text('Push')),
                      DropdownMenuItem(value: 'InApp', child: Text('In-app')),
                    ],
                    onChanged: (value) {
                      setDialogState(() => channel = value);
                    },
                  ),
                  const SizedBox(height: MobileSpacing.xs),
                  TextField(
                    controller: locale,
                    maxLength: 16,
                    decoration: const InputDecoration(labelText: 'Locale'),
                  ),
                  TextField(
                    controller: category,
                    maxLength: 100,
                    decoration: const InputDecoration(labelText: 'Category'),
                  ),
                  if (channel == 'Email')
                    TextField(
                      controller: subject,
                      maxLength: 500,
                      decoration: const InputDecoration(
                        labelText: 'Subject template',
                      ),
                    ),
                  TextField(
                    controller: body,
                    maxLines: 6,
                    maxLength: 10000,
                    decoration: const InputDecoration(
                      labelText: 'Message template',
                      alignLabelWithHint: true,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Create override'),
              ),
            ],
          ),
        ),
      );
      if (result != true || !mounted) return;
      final selectedChannel = channel;
      if (key.text.trim().isEmpty ||
          selectedChannel == null ||
          locale.text.trim().isEmpty ||
          category.text.trim().isEmpty ||
          body.text.trim().isEmpty ||
          (selectedChannel == 'Email' && subject.text.trim().isEmpty)) {
        _message('Complete all required template fields.');
        return;
      }
      final templateKey = key.text.trim();
      await _run('template:$templateKey', () async {
        await hospitalityApi.postJson(
          'notification-templates',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {
            'templateKey': templateKey,
            'channel': selectedChannel,
            'locale': locale.text.trim(),
            'subjectTemplate': selectedChannel == 'Email'
                ? subject.text.trim()
                : null,
            'bodyTemplate': body.text.trim(),
            'category': category.text.trim(),
          },
        );
      });
    } finally {
      key.dispose();
      locale.dispose();
      category.dispose();
      subject.dispose();
      body.dispose();
    }
  }

  Future<(Map<String, String>, String?)?> _askTemplateSampleData({
    required bool includeRecipient,
  }) async {
    final sample = TextEditingController();
    final recipient = TextEditingController();
    String? validationError;
    try {
      return await showDialog<(Map<String, String>, String?)>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(
              includeRecipient ? 'Send test notification' : 'Preview template',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: sample,
                    minLines: 4,
                    maxLines: 8,
                    decoration: const InputDecoration(
                      labelText: 'Sample data (JSON string values)',
                      alignLabelWithHint: true,
                    ),
                  ),
                  if (includeRecipient) ...[
                    const SizedBox(height: MobileSpacing.buttonVertical),
                    TextField(
                      controller: recipient,
                      decoration: const InputDecoration(
                        labelText: 'Recipient (optional)',
                        helperText:
                            'Email templates require an email address; other channels default to your account.',
                      ),
                    ),
                  ],
                  if (validationError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: MobileSpacing.xs),
                      child: Text(
                        validationError!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  try {
                    final decoded = jsonDecode(sample.text);
                    if (decoded is! Map ||
                        decoded.keys.any((key) => key is! String) ||
                        decoded.values.any((value) => value is! String)) {
                      setDialogState(
                        () => validationError =
                            'Sample data must be a JSON object with string values.',
                      );
                      return;
                    }
                    Navigator.pop(context, (
                      Map<String, String>.from(decoded),
                      includeRecipient && recipient.text.trim().isNotEmpty
                          ? recipient.text.trim()
                          : null,
                    ));
                  } on FormatException {
                    setDialogState(
                      () => validationError = 'Enter valid JSON sample data.',
                    );
                  }
                },
                child: Text(includeRecipient ? 'Send test' : 'Preview'),
              ),
            ],
          ),
        ),
      );
    } finally {
      sample.dispose();
      recipient.dispose();
    }
  }

  Future<void> _showTemplateHistory(Map<String, dynamic> template) async {
    if (!_canManageTemplates) {
      _message('Only tenant owners and managers can view template history.');
      return;
    }
    final templateKey = _text(template, ['templateKey']);
    final channel = _text(template, ['channel']);
    if (templateKey == null || channel == null) return;
    try {
      final versions = await hospitalityApi.getRows(
        'notification-templates/history',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {
          'templateKey': templateKey,
          'channel': channel,
          'locale': _text(template, ['locale']) ?? 'en',
        },
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('$templateKey version history'),
          content: SizedBox(
            width: double.maxFinite,
            child: versions.isEmpty
                ? const Text('No tenant override versions exist.')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final version in versions)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Version ${_text(version, ['version']) ?? '—'}'
                            '${version['isCurrent'] == true ? ' · current' : ''}',
                          ),
                          subtitle: Text(
                            _text(version, ['updatedAt', 'createdAt']) ??
                                'Date unavailable',
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _revokeKey(Map<String, dynamic> key) async {
    final id = _text(key, ['id']);
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revoke API key?'),
        content: Text(
          'Applications using "${_text(key, ['name']) ?? 'this key'}" will lose access immediately.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Revoke key'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(id, () async {
      await hospitalityApi.postJson(
        'api-keys/$id/revoke',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
    });
  }

  Future<void> _editTemplate(Map<String, dynamic> template) async {
    if (!_canManageTemplates) {
      _message('Only tenant owners and managers can edit template overrides.');
      return;
    }
    final templateKey = _text(template, ['templateKey']) ?? '';
    final channel = _text(template, ['channel']) ?? 'Email';
    final locale = _text(template, ['locale']) ?? 'en';
    final category = _text(template, ['category']) ?? '';
    final subjectController = TextEditingController(
      text: _text(template, ['subjectTemplate']) ?? '',
    );
    final bodyController = TextEditingController(
      text: _text(template, ['bodyTemplate']) ?? '',
    );
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Edit $templateKey'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (channel == 'Email')
                TextField(
                  controller: subjectController,
                  decoration: const InputDecoration(labelText: 'Subject'),
                ),
              const SizedBox(height: MobileSpacing.xs),
              TextField(
                controller: bodyController,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Message body',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save override'),
          ),
        ],
      ),
    );
    final subject = subjectController.text.trim();
    final messageBody = bodyController.text.trim();
    subjectController.dispose();
    bodyController.dispose();
    if (result != true || !mounted) {
      return;
    }
    if (messageBody.isEmpty || (channel == 'Email' && subject.isEmpty)) {
      _message('Enter a message body.');
      return;
    }
    await _run(templateKey, () async {
      await hospitalityApi.postJson(
        'notification-templates',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'templateKey': templateKey,
          'channel': channel,
          'locale': locale,
          'subjectTemplate': channel == 'Email' && subject.isNotEmpty
              ? subject
              : null,
          'bodyTemplate': messageBody,
          'category': category,
        },
      );
    });
  }

  Future<void> _removeTemplateOverride(Map<String, dynamic> template) async {
    if (!_canManageTemplates) {
      _message(
        'Only tenant owners and managers can remove template overrides.',
      );
      return;
    }
    if (template['isTenantOverride'] != true) {
      _message('This effective template is a platform default.');
      return;
    }
    final templateKey = _text(template, ['templateKey']);
    final channel = _text(template, ['channel']);
    final locale = _text(template, ['locale']) ?? 'en';
    if (templateKey == null || channel == null) return;
    await _run(templateKey, () async {
      await hospitalityApi.deleteJson(
        'notification-templates',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {
          'templateKey': templateKey,
          'channel': channel,
          'locale': locale,
        },
      );
    });
  }

  Future<void> _previewTemplate(Map<String, dynamic> template) async {
    if (!_canManageTemplates) {
      _message('Only tenant owners and managers can preview templates.');
      return;
    }
    final id = _text(template, ['id']);
    if (id == null) return;
    final input = await _askTemplateSampleData(includeRecipient: false);
    if (input == null || !mounted) return;
    try {
      final response = await hospitalityApi.postJson(
        'notification-templates/$id/preview',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'sampleData': input.$1},
      );
      if (!mounted) return;
      if (response is! Map) {
        throw const FormatException('The preview response is invalid.');
      }
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Template preview'),
          content: SingleChildScrollView(
            child: Text(
              [
                if (_text(Map<String, dynamic>.from(response), ['subject'])
                    case final String subject when subject.isNotEmpty)
                  'Subject: $subject',
                _text(Map<String, dynamic>.from(response), ['body']) ??
                    'No rendered body.',
              ].join('\n\n'),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _sendTemplateTest(Map<String, dynamic> template) async {
    if (!_canManageTemplates) {
      _message('Only tenant owners and managers can send template tests.');
      return;
    }
    final id = _text(template, ['id']);
    if (id == null) return;
    final input = await _askTemplateSampleData(includeRecipient: true);
    if (input == null || !mounted) return;
    if (_text(template, ['channel']) == 'Email' &&
        (input.$2 == null || input.$2!.isEmpty)) {
      _message('Enter a recipient email address for an Email template test.');
      return;
    }
    try {
      final response = await hospitalityApi.postJson(
        'notification-templates/$id/send-test',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'sampleData': input.$1, 'recipient': input.$2},
      );
      if (response is! Map) {
        throw const FormatException('The test-delivery response is invalid.');
      }
      if (!mounted) return;
      final result = Map<String, dynamic>.from(response);
      final warnings = result['warnings'] is List
          ? (result['warnings'] as List).whereType<String>().toList()
          : const <String>[];
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            result['delivered'] == true ? 'Test delivered' : 'Test result',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_text(result, ['message']) ?? 'Test delivery completed.'),
              if (warnings.isNotEmpty) ...[
                const SizedBox(height: MobileSpacing.xs),
                for (final warning in warnings) Text(warning),
              ],
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Widget _buildApiKeysTab() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _AdminEmpty(
        message:
            'API keys inherit their selected Staff or Manager role. Owner access cannot be granted to an API key. Store each key in a secure secret manager; it is shown only once.',
      ),
      if (_apiKeyError != null)
        _AdminError(message: _apiKeyError!, onRetry: _load),
      if (_keys.isEmpty)
        const _AdminEmpty(message: 'No API keys have been issued.'),
      for (final key in _keys)
        Card(
          margin: const EdgeInsets.only(top: MobileSpacing.buttonVertical),
          child: ListTile(
            title: Text(
              _text(key, ['name']) ?? 'API key',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: MobileSpacing.xxs),
              child: Text(
                '${_text(key, ['role']) ?? 'Unknown role'} · '
                '${key['isActive'] == true ? 'Active' : 'Revoked'}\n'
                'Last used: ${_text(key, ['lastUsedAt']) ?? 'Never'} · '
                'Expires: ${_text(key, ['expiresAt']) ?? 'Never'}',
              ),
            ),
            isThreeLine: true,
            trailing: key['isActive'] == true
                ? IconButton(
                    tooltip: 'Revoke API key',
                    onPressed: _busyId == _text(key, ['id'])
                        ? null
                        : () => _revokeKey(key),
                    icon: const Icon(Icons.block_outlined),
                  )
                : null,
          ),
        ),
      const SizedBox(height: MobileSpacing.buttonVertical),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: _busyId == null ? _createApiKey : null,
          icon: const Icon(Icons.key_outlined),
          label: const Text('Create API key'),
        ),
      ),
    ],
  );

  Widget _buildApiKeysOnly() => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        if (!_canManageApiKeys)
          const _AdminEmpty(message: 'Only tenant owners can manage API keys.')
        else
          _buildApiKeysTab(),
      ],
    ),
  );

  Future<void> _deleteRecord(String id, {required bool apiKey}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete integration?'),
        content: const Text('This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(id, () async {
      await hospitalityApi.deleteJson(
        '${apiKey ? 'api-keys' : 'webhooks'}/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
    });
  }

  Future<void> _run(String id, Future<void> Function() request) async {
    setState(() => _busyId = id);
    try {
      await request();
      if (mounted) _message('Integration updated.');
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildTemplateTab() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_templateError != null)
        _AdminError(message: _templateError!, onRetry: _load),
      if (!_canManageTemplates)
        const _AdminEmpty(
          message:
              'Notification templates require the tenant owner or manager role.',
        ),
      if (_canManageTemplates)
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(
              bottom: MobileSpacing.buttonVertical,
            ),
            child: OutlinedButton.icon(
              onPressed: _createTemplateOverride,
              icon: const Icon(Icons.add),
              label: const Text('New override'),
            ),
          ),
        ),
      if (_templates.isEmpty)
        const _AdminEmpty(message: 'No effective notification templates.'),
      for (final template in _templates)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(MobileSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_text(template, ['templateKey']) ?? 'Template'} · '
                  '${_text(template, ['channel']) ?? ''}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: MobileSpacing.xxs),
                Text(
                  '${template['isTenantOverride'] == true ? 'Tenant override' : 'Platform default'} '
                  '· locale ${_text(template, ['locale']) ?? 'en'}',
                  style: const TextStyle(color: MobilePalette.mutedText),
                ),
                const SizedBox(height: MobileSpacing.xs),
                Wrap(
                  spacing: MobileSpacing.xs,
                  children: [
                    OutlinedButton(
                      onPressed: () => _previewTemplate(template),
                      child: const Text('Preview'),
                    ),
                    OutlinedButton(
                      onPressed: () => _sendTemplateTest(template),
                      child: const Text('Send test'),
                    ),
                    OutlinedButton(
                      onPressed: () => _showTemplateHistory(template),
                      child: const Text('Version history'),
                    ),
                    FilledButton(
                      onPressed: () => _editTemplate(template),
                      child: const Text('Save new version'),
                    ),
                    if (template['isTenantOverride'] == true)
                      TextButton(
                        onPressed: () => _removeTemplateOverride(template),
                        child: const Text('Revert to default'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _buildSalesChannelsTab() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_channelError != null)
        _AdminError(message: _channelError!, onRetry: _load),
      if (_channels.isEmpty)
        const _AdminEmpty(
          message:
              'No sales-channel connections are configured. Owner credentials can be configured through the web sales-channel workspace.',
        )
      else
        for (final channel in _channels)
          Card(
            child: ListTile(
              title: Text(_text(channel, ['provider']) ?? 'Sales channel'),
              subtitle: Text(_text(channel, ['status']) ?? 'Unknown status'),
            ),
          ),
      const SizedBox(height: MobileSpacing.sm),
      const Text(
        'Product review and inbound orders',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: MobileSpacing.xs),
      if (_channelReviews.isEmpty)
        const _AdminEmpty(
          message: 'No sales-channel product reviews are awaiting action.',
        )
      else
        for (final review in _channelReviews)
          Card(
            child: ListTile(
              title: Text(
                _text(review, ['provider']) ??
                    _text(review, ['name']) ??
                    'Channel review',
              ),
              subtitle: Text(_text(review, ['status']) ?? 'Pending'),
            ),
          ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.apiKeysOnly ? 'API keys' : 'Integrations'),
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _AdminError(message: _error!, onRetry: _load)
        : widget.apiKeysOnly
        ? _buildApiKeysOnly()
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              children: [
                Wrap(
                  spacing: MobileSpacing.xxsPlus,
                  runSpacing: MobileSpacing.xxs,
                  children: [
                    if (_canManageApiKeys)
                      ChoiceChip(
                        label: const Text('API keys'),
                        selected: _integrationTab == 'api-keys',
                        onSelected: (_) =>
                            setState(() => _integrationTab = 'api-keys'),
                      ),
                    ChoiceChip(
                      label: const Text('Webhooks'),
                      selected: _integrationTab == 'webhooks',
                      onSelected: (_) =>
                          setState(() => _integrationTab = 'webhooks'),
                    ),
                    ChoiceChip(
                      label: const Text('Templates'),
                      selected: _integrationTab == 'templates',
                      onSelected: (_) =>
                          setState(() => _integrationTab = 'templates'),
                    ),
                    ChoiceChip(
                      label: const Text('Sales channels'),
                      selected: _integrationTab == 'sales-channels',
                      onSelected: (_) =>
                          setState(() => _integrationTab = 'sales-channels'),
                    ),
                  ],
                ),
                const SizedBox(height: MobileSpacing.sm),
                if (_integrationTab == 'api-keys' && _canManageApiKeys)
                  _buildApiKeysTab(),
                if (_integrationTab == 'webhooks') ...[
                  if (_webhookError != null)
                    _AdminError(message: _webhookError!, onRetry: _load),
                  _IntegrationList(
                    title: 'Webhooks',
                    items: _webhooks,
                    nameKeys: const ['url'],
                    trailingFor: (item) => IconButton(
                      tooltip: 'Delete webhook',
                      onPressed: _busyId == _text(item, ['id'])
                          ? null
                          : () => _deleteRecord(
                              _text(item, ['id']) ?? '',
                              apiKey: false,
                            ),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: _createWebhook,
                      icon: const Icon(Icons.add_link),
                      label: const Text('Create webhook'),
                    ),
                  ),
                ],
                if (_integrationTab == 'templates') _buildTemplateTab(),
                if (_integrationTab == 'sales-channels')
                  _buildSalesChannelsTab(),
              ],
            ),
          ),
  );
}

class _IntegrationList extends StatelessWidget {
  const _IntegrationList({
    required this.title,
    required this.items,
    required this.nameKeys,
    required this.trailingFor,
  });

  final String title;
  final List<Map<String, dynamic>> items;
  final List<String> nameKeys;
  final Widget Function(Map<String, dynamic>) trailingFor;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        MobileSpacing.fieldInset,
        MobileSpacing.fieldInset,
        MobileSpacing.xs,
        MobileSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$title · ${items.length}',
            style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: MobileSpacing.sm),
              child: Text(
                'No integrations configured.',
                style: TextStyle(color: MobilePalette.mutedText),
              ),
            ),
          for (final item in items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_text(item, nameKeys) ?? 'Integration'),
              subtitle: Text(
                [
                  _text(item, ['role', 'eventTypes']),
                  item['isActive'] == null
                      ? null
                      : item['isActive'] == true
                      ? 'Active'
                      : 'Inactive',
                ].whereType<String>().join(' · '),
              ),
              trailing: trailingFor(item),
            ),
        ],
      ),
    ),
  );
}

class _AdminError extends StatelessWidget {
  const _AdminError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.sync_problem_outlined,
            color: MobilePalette.errorText,
          ),
          const SizedBox(height: MobileSpacing.xs),
          const Text('This workspace could not be loaded.'),
          const SizedBox(height: MobileSpacing.xxs),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: MobileSpacing.sm),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

class _AdminEmpty extends StatelessWidget {
  const _AdminEmpty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    decoration: BoxDecoration(
      color: MobilePalette.neutralSurfaceMedium,
      borderRadius: BorderRadius.circular(MobileRadius.compactPlus),
      border: Border.all(color: line),
    ),
    child: Text(
      message,
      style: const TextStyle(
        color: ink,
        height: MobileTypography.bodyLineHeight,
      ),
    ),
  );
}

class _AdminKeyValue extends StatelessWidget {
  const _AdminKeyValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MobileSummaryRow(
    label: _humanLabel(label),
    value: SelectableText(value),
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xxs),
    labelStyle: const TextStyle(
      color: MobilePalette.mutedText,
      fontSize: MobileTypography.bodySmall,
    ),
  );
}

String? _text(dynamic record, List<String> keys) {
  if (record is! Map) return null;
  for (final key in keys) {
    final value = record[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }
  }
  return null;
}

String _humanLabel(String key) {
  final words = key.replaceAllMapped(
    RegExp(r'([a-z0-9])([A-Z])'),
    (match) => '${match[1]} ${match[2]}',
  );
  return words[0].toUpperCase() + words.substring(1);
}
