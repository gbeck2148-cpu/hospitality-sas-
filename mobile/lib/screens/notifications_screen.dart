import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<Map<String, dynamic>> _notifications = [];
  List<_NotificationPreference> _preferences = [];
  final List<Map<String, dynamic>> _pushDevices = [];
  int _unreadCount = 0;
  Object? _loadError;
  bool _loading = true;
  String? _savingPreference;
  String? _busyNotification;
  bool _markingAllRead = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _tabs.addListener(_onTabChanged);
    _load();
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (mounted && !_tabs.indexIsChanging) setState(() {});
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'notifications',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: const {'skip': '0', 'take': '50'},
        ),
        hospitalityApi.getJson(
          'notifications/preferences',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'notifications/devices',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      final inbox = responses[0];
      final rawPreferences = responses[1];
      final rawDevices = responses[2];
      if (rawDevices is! List<Map<String, dynamic>>) {
        throw const ApiFailure(
          'The push devices endpoint returned invalid data.',
        );
      }
      if (inbox is! Map ||
          inbox['items'] is! List ||
          inbox['unreadCount'] is! num) {
        throw const ApiFailure(
          'The notifications endpoint returned invalid data.',
        );
      }
      if (rawPreferences is! List) {
        throw const ApiFailure(
          'The notification preferences endpoint returned invalid data.',
        );
      }
      final preferences =
          rawPreferences.map((item) {
            if (item is! Map) {
              throw const ApiFailure(
                'The notification preferences endpoint returned an invalid item.',
              );
            }
            return _NotificationPreference.fromJson(item);
          }).toList()..sort((left, right) {
            final categoryOrder = left.category.compareTo(right.category);
            return categoryOrder != 0
                ? categoryOrder
                : left.channel.compareTo(right.channel);
          });
      if (!mounted) return;
      setState(() {
        _notifications = (inbox['items'] as List).map((item) {
          if (item is! Map ||
              item['id'] is! String ||
              item['title'] is! String ||
              item['body'] is! String ||
              item['isRead'] is! bool) {
            throw const ApiFailure(
              'The notifications endpoint returned an invalid item.',
            );
          }
          return Map<String, dynamic>.from(item);
        }).toList();
        _unreadCount = (inbox['unreadCount'] as num).toInt();
        _preferences = preferences;
        _pushDevices
          ..clear()
          ..addAll(rawDevices);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error;
        _loading = false;
      });
    }
  }

  Future<void> _markRead(Map<String, dynamic> notification) async {
    final id = _value(notification, 'id');
    if (id == null) return;
    setState(() => _busyNotification = id);
    try {
      await hospitalityApi.postJson(
        'notifications/$id/read',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      if (!mounted) return;
      setState(() {
        notification['isRead'] = true;
        _unreadCount = (_unreadCount - 1).clamp(0, 1 << 31);
      });
    } catch (error) {
      if (mounted) {
        _showMessage(_errorMessage(error, 'Could not mark as read.'));
      }
    } finally {
      if (mounted) setState(() => _busyNotification = null);
    }
  }

  Future<void> _markAllRead() async {
    setState(() => _markingAllRead = true);
    try {
      await hospitalityApi.postJson(
        'notifications/read-all',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      if (!mounted) return;
      setState(() {
        for (final notification in _notifications) {
          notification['isRead'] = true;
        }
        _unreadCount = 0;
      });
    } catch (error) {
      if (mounted) {
        _showMessage(
          _errorMessage(error, 'Could not mark notifications as read.'),
        );
      }
    } finally {
      if (mounted) setState(() => _markingAllRead = false);
    }
  }

  Future<void> _removeNotification(Map<String, dynamic> notification) async {
    final id = _value(notification, 'id');
    if (id == null) return;
    setState(() => _busyNotification = id);
    try {
      await hospitalityApi.deleteJson(
        'notifications/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (!mounted) return;
      setState(() {
        _notifications.removeWhere((item) => _value(item, 'id') == id);
        if (notification['isRead'] != true) {
          _unreadCount = (_unreadCount - 1).clamp(0, 1 << 31);
        }
      });
    } catch (error) {
      if (mounted) {
        _showMessage(_errorMessage(error, 'Could not remove notification.'));
      }
    } finally {
      if (mounted) setState(() => _busyNotification = null);
    }
  }

  Future<void> _setPreference(
    _NotificationPreference preference,
    bool enabled,
  ) async {
    final key = '${preference.category}:${preference.channel}';
    setState(() => _savingPreference = key);
    try {
      await hospitalityApi.putJson(
        'notifications/preferences',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'category': preference.category,
          'channel': preference.channel,
          'isEnabled': enabled,
        },
      );
      if (!mounted) return;
      setState(() => preference.isEnabled = enabled);
    } catch (error) {
      if (mounted) {
        _showMessage(
          _errorMessage(error, 'Could not save notification preference.'),
        );
      }
    } finally {
      if (mounted) setState(() => _savingPreference = null);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _errorMessage(Object error, String fallback) =>
      error is ApiFailure ? error.message : '$fallback $error';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Notifications'),
      actions: [
        if (_tabs.index == 0 && _unreadCount > 0)
          TextButton(
            onPressed: _markingAllRead || _loading ? null : _markAllRead,
            child: Text(_markingAllRead ? 'Marking…' : 'Read all'),
          ),
        IconButton(
          tooltip: 'Refresh notifications',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
      bottom: TabBar(
        controller: _tabs,
        tabs: [
          Tab(text: _unreadCount > 0 ? 'Inbox ($_unreadCount)' : 'Inbox'),
          const Tab(text: 'Preferences'),
          const Tab(text: 'Devices'),
        ],
      ),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _loadError != null
        ? _NotificationsError(error: _loadError!, onRetry: _load)
        : TabBarView(
            controller: _tabs,
            children: [_buildInbox(), _buildPreferences(), _buildDevices()],
          ),
  );

  Widget _buildInbox() {
    if (_notifications.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: MobileLayout.emptyStateHeight),
            Icon(
              Icons.notifications_none,
              size: MobileIconSize.hero,
              color: indigo,
            ),
            SizedBox(height: MobileSpacing.sm),
            Center(
              child: Text(
                'No notifications yet.',
                style: TextStyle(
                  color: MobilePalette.alternateNeutralText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          MobileSpacing.sm,
          MobileSpacing.md,
          MobileSpacing.xl,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _notifications.length,
        separatorBuilder: (_, _) =>
            const Divider(height: MobileLayout.dividerExtent),
        itemBuilder: (context, index) {
          final notification = _notifications[index];
          final title = _value(notification, 'title') ?? 'Notification';
          final isRead = notification['isRead'] == true;
          final createdAt = DateTime.tryParse(
            _value(notification, 'createdAt') ?? '',
          )?.toLocal();
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: MobileSpacing.sm,
              vertical: MobileSpacing.xxs,
            ),
            tileColor: isRead ? null : MobilePalette.infoSurfaceBright,
            leading: Icon(
              isRead
                  ? Icons.notifications_none
                  : Icons.notifications_active_outlined,
              color: isRead ? MobilePalette.mutedText : indigo,
            ),
            title: Text(
              title,
              style: TextStyle(
                fontWeight: isRead ? FontWeight.w500 : FontWeight.w700,
                color: enamel,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: MobileSpacing.xxs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_value(notification, 'body') ?? ''),
                  if (createdAt != null)
                    Padding(
                      padding: const EdgeInsets.only(top: MobileSpacing.dense),
                      child: Text(
                        MaterialLocalizations.of(
                          context,
                        ).formatFullDate(createdAt),
                        style: const TextStyle(
                          color: MobilePalette.mutedText,
                          fontSize: MobileTypography.bodySmall,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            trailing: PopupMenuButton<String>(
              enabled: _busyNotification != _value(notification, 'id'),
              tooltip: 'Notification actions',
              onSelected: (action) {
                if (action == 'read') _markRead(notification);
                if (action == 'remove') _removeNotification(notification);
              },
              itemBuilder: (_) => [
                if (!isRead)
                  const PopupMenuItem(
                    value: 'read',
                    child: Text('Mark as read'),
                  ),
                const PopupMenuItem(value: 'remove', child: Text('Remove')),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildDevices() => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(
        MobileSpacing.md,
        MobileSpacing.md,
        MobileSpacing.md,
        MobileSpacing.xl,
      ),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const Text(
          'Push devices registered to this account.',
          style: TextStyle(color: MobilePalette.alternateNeutralText),
        ),
        const SizedBox(height: MobileSpacing.sm),
        if (_pushDevices.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(MobileSpacing.md),
              child: Text(
                'No push devices are registered.',
                style: TextStyle(color: MobilePalette.mutedText),
              ),
            ),
          )
        else
          for (final device in _pushDevices) ...[
            Card(
              child: ListTile(
                leading: Icon(
                  (_value(device, 'platform') ?? '').toLowerCase() == 'ios'
                      ? Icons.phone_iphone
                      : Icons.phone_android,
                  color: indigo,
                ),
                title: Text(
                  _value(device, 'deviceLabel') ??
                      _value(device, 'platform') ??
                      'Push device',
                  style: const TextStyle(
                    color: enamel,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  '${_value(device, 'provider') ?? 'Provider unavailable'} · '
                  '${device['isActive'] == true ? 'Active' : 'Inactive'}',
                ),
              ),
            ),
            const SizedBox(height: MobileSpacing.xs),
          ],
      ],
    ),
  );

  Widget _buildPreferences() {
    if (_preferences.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: MobileLayout.emptyStateHeight),
            Icon(Icons.tune, size: MobileIconSize.emptyState, color: indigo),
            SizedBox(height: MobileSpacing.sm),
            Center(
              child: Text(
                'No notification categories configured yet.',
                style: TextStyle(color: MobilePalette.alternateNeutralText),
              ),
            ),
          ],
        ),
      );
    }

    final categories = <String, List<_NotificationPreference>>{};
    for (final preference in _preferences) {
      categories.putIfAbsent(preference.category, () => []).add(preference);
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          MobileSpacing.md,
          MobileSpacing.md,
          MobileSpacing.xl,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const Text(
            'Choose which notifications you receive and on which channels.',
            style: TextStyle(color: MobilePalette.alternateNeutralText),
          ),
          const SizedBox(height: MobileSpacing.sm),
          for (final entry in categories.entries)
            Card(
              margin: const EdgeInsets.only(
                bottom: MobileSpacing.buttonVertical,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  MobileSpacing.fieldInset,
                  MobileSpacing.buttonVertical,
                  MobileSpacing.fieldInset,
                  MobileSpacing.xs,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.key,
                      style: const TextStyle(
                        color: enamel,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    for (final preference in entry.value)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(_channelLabel(preference.channel)),
                        value: preference.isEnabled,
                        onChanged:
                            preference.supported &&
                                _savingPreference !=
                                    '${preference.category}:${preference.channel}'
                            ? (enabled) => _setPreference(preference, enabled)
                            : null,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NotificationPreference {
  _NotificationPreference({
    required this.category,
    required this.channel,
    required this.isEnabled,
    required this.supported,
  });

  final String category;
  final String channel;
  bool isEnabled;
  final bool supported;

  factory _NotificationPreference.fromJson(Map<dynamic, dynamic> json) {
    final category = json['category'];
    final rawChannel = json['channel'];
    if (category is! String || rawChannel == null) {
      throw const ApiFailure(
        'A notification preference is missing its category or channel.',
      );
    }
    final channel = switch (rawChannel) {
      0 => 'Email',
      1 => 'Push',
      2 => 'InApp',
      String value => value,
      _ => rawChannel.toString(),
    };
    const supportedChannels = {'Email', 'Push', 'InApp'};
    return _NotificationPreference(
      category: category,
      channel: channel,
      isEnabled: json['isEnabled'] == true,
      supported: supportedChannels.contains(channel),
    );
  }
}

String _channelLabel(String channel) => switch (channel) {
  'Email' => 'Email',
  'Push' => 'Push',
  'InApp' => 'In-app',
  _ => 'Other channel ($channel)',
};

String? _value(Map<String, dynamic> record, String key) {
  final value = record[key];
  if (value == null || value.toString().trim().isEmpty) return null;
  return value.toString();
}

class _NotificationsError extends StatelessWidget {
  const _NotificationsError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_outlined,
            size: MobileIconSize.emptyState,
            color: indigo,
          ),
          const SizedBox(height: MobileSpacing.sm),
          const Text(
            'Could not load notifications',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.xxsPlus),
          Text(
            error.toString(),
            textAlign: TextAlign.center,
            style: const TextStyle(color: MobilePalette.alternateNeutralText),
          ),
          const SizedBox(height: MobileSpacing.sm),
          FilledButton.tonal(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
